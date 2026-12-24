// The simulation on wgpu-native v29 (Linux). Without its headers this file still builds and
// gore_open answers 0, so the app runs without blood. macOS uses gore_mac.m.
#include "gore.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static char g_error[512];

size_t gore_error(uint8_t *out, size_t n) {
    size_t len = strlen(g_error);
    if (out && n) memcpy(out, g_error, len < n ? len : n);
    return len;
}

#if defined(__linux__) && __has_include(<webgpu/webgpu.h>) && __has_include(<webgpu/wgpu.h>)
#include <webgpu/webgpu.h>
#include <webgpu/wgpu.h>

// Links wgpu_native only when its headers were here at compile time.
__asm__(".pushsection .deplibs,\"MS\",@llvm_dependent_libraries,1\n.asciz \"wgpu_native\"\n.popsection");

static const char SHADER[] = {
#embed "gore.wgsl"
    , 0};

enum { FLOW_A, FLOW_B, POOL_A, POOL_B, STAMP_A, STAMP_B, SHADE_A, SHADE_B, DROPS, AIR, GROUPS };
enum { P_DROPS, P_FLOW, P_POOL, P_STAMP, P_AIR, P_SHADE, PIPES };

typedef struct {
    WGPUInstance instance;
    WGPUAdapter adapter;
    WGPUDevice device;
    WGPUQueue queue;
    WGPUComputePipeline compute[3];
    WGPURenderPipeline render[3];
    WGPUSampler sampler;
    WGPUBuffer params, drops, level[2], readback;
    WGPUTexture film[2], solid, air, target;
    WGPUTextureView film_v[2], solid_v, air_v, target_v;
    WGPUBindGroup frame[PIPES], group[GROUPS];
    uint32_t w, h, tw, th, next, at;
    int broken;
} Gore;

static WGPUStringView sv(const char *s) { return (WGPUStringView){s, WGPU_STRLEN}; }

static void note(const char *what, WGPUStringView m) {
    size_t n = m.length == WGPU_STRLEN ? (m.data ? strlen(m.data) : 0) : m.length;
    snprintf(g_error, sizeof g_error, "%s: %.*s", what, (int)(n > 400 ? 400 : n), m.data ? m.data : "");
}

static void on_adapter(WGPURequestAdapterStatus st, WGPUAdapter a, WGPUStringView m, void *u, void *v) {
    (void)v;
    if (st == WGPURequestAdapterStatus_Success) *(WGPUAdapter *)u = a;
    else note("adapter", m);
}
static void on_device(WGPURequestDeviceStatus st, WGPUDevice d, WGPUStringView m, void *u, void *v) {
    (void)v;
    if (st == WGPURequestDeviceStatus_Success) *(WGPUDevice *)u = d;
    else note("device", m);
}
static void on_error(WGPUDevice const *d, WGPUErrorType t, WGPUStringView m, void *u, void *v) {
    (void)d, (void)t, (void)v;
    note("gpu", m);
    ((Gore *)u)->broken = 1;
}
static void on_map(WGPUMapAsyncStatus st, WGPUStringView m, void *u, void *v) {
    (void)m, (void)v;
    *(int *)u = st == WGPUMapAsyncStatus_Success ? 1 : -1;
}

static WGPUBuffer buffer(Gore *g, uint64_t size, WGPUBufferUsage usage) {
    WGPUBufferDescriptor d = {.usage = usage | WGPUBufferUsage_CopyDst, .size = size};
    return wgpuDeviceCreateBuffer(g->device, &d);
}

static WGPUTexture texture(Gore *g, uint32_t w, uint32_t h, WGPUTextureFormat f, WGPUTextureUsage usage, WGPUTextureView *view) {
    WGPUTextureDescriptor d = {
        .usage = usage, .dimension = WGPUTextureDimension_2D, .size = {w, h, 1},
        .format = f, .mipLevelCount = 1, .sampleCount = 1};
    WGPUTexture t = wgpuDeviceCreateTexture(g->device, &d);
    *view = t ? wgpuTextureCreateView(t, NULL) : NULL;
    return t;
}

static WGPUBindGroupLayout layout(Gore *g, int pipe, uint32_t group) {
    return pipe < 3 ? wgpuComputePipelineGetBindGroupLayout(g->compute[pipe], group)
                    : wgpuRenderPipelineGetBindGroupLayout(g->render[pipe - 3], group);
}

static WGPUBindGroup bind(Gore *g, int pipe, uint32_t group, const WGPUBindGroupEntry *e, size_t n) {
    WGPUBindGroupLayout l = layout(g, pipe, group);
    WGPUBindGroupDescriptor d = {.layout = l, .entryCount = n, .entries = e};
    WGPUBindGroup b = wgpuDeviceCreateBindGroup(g->device, &d);
    wgpuBindGroupLayoutRelease(l);
    return b;
}

#define BUF(slot, b) {.binding = (slot), .buffer = (b), .size = WGPU_WHOLE_SIZE}
#define TEX(slot, v) {.binding = (slot), .textureView = (v)}
#define DROP(fn, x) do { if (x) { fn(x); (x) = NULL; } } while (0)

static void free_sized(Gore *g) {
    for (int i = 0; i < GROUPS; i++) DROP(wgpuBindGroupRelease, g->group[i]);
    for (int i = 0; i < 2; i++) {
        DROP(wgpuTextureViewRelease, g->film_v[i]);
        DROP(wgpuTextureRelease, g->film[i]);
        DROP(wgpuBufferRelease, g->level[i]);
    }
    DROP(wgpuTextureViewRelease, g->solid_v);
    DROP(wgpuTextureRelease, g->solid);
    DROP(wgpuTextureViewRelease, g->air_v);
    DROP(wgpuTextureRelease, g->air);
    DROP(wgpuTextureViewRelease, g->target_v);
    DROP(wgpuTextureRelease, g->target);
    DROP(wgpuBufferRelease, g->readback);
}

static uint32_t pitch(uint32_t tw) { return (tw * 4u + 255u) & ~255u; }

static int make_sized(Gore *g, uint32_t w, uint32_t h, uint32_t tw, uint32_t th) {
    const WGPUTextureUsage film = WGPUTextureUsage_StorageBinding | WGPUTextureUsage_TextureBinding |
                                  WGPUTextureUsage_RenderAttachment | WGPUTextureUsage_CopySrc | WGPUTextureUsage_CopyDst;
    g->w = w, g->h = h, g->tw = tw, g->th = th, g->at = 0;
    for (int i = 0; i < 2; i++) {
        g->film[i] = texture(g, w, h, WGPUTextureFormat_RGBA16Float, film, &g->film_v[i]);
        g->level[i] = buffer(g, w * 8ull, WGPUBufferUsage_Storage | WGPUBufferUsage_CopySrc);
    }
    g->solid = texture(g, w, h, WGPUTextureFormat_R8Unorm, WGPUTextureUsage_TextureBinding | WGPUTextureUsage_CopyDst, &g->solid_v);
    g->air = texture(g, w, h, WGPUTextureFormat_R16Float, WGPUTextureUsage_TextureBinding | WGPUTextureUsage_RenderAttachment, &g->air_v);
    g->target = texture(g, tw, th, WGPUTextureFormat_RGBA8Unorm, WGPUTextureUsage_RenderAttachment | WGPUTextureUsage_CopySrc, &g->target_v);
    WGPUBufferDescriptor rb = {.usage = WGPUBufferUsage_MapRead | WGPUBufferUsage_CopyDst, .size = (uint64_t)pitch(tw) * th};
    g->readback = wgpuDeviceCreateBuffer(g->device, &rb);
    for (int i = 0; i < 2; i++) {
        WGPUBindGroupEntry flow[] = {TEX(2, g->film_v[i]), TEX(3, g->solid_v), TEX(4, g->film_v[1 - i])};
        g->group[FLOW_A + i] = bind(g, P_FLOW, 1, flow, 3);
        WGPUBindGroupEntry pool[] = {TEX(2, g->film_v[i]), TEX(3, g->solid_v), BUF(5, g->level[i]), BUF(6, g->level[1 - i])};
        g->group[POOL_A + i] = bind(g, P_POOL, 1, pool, 4);
        WGPUBindGroupEntry shade[] = {TEX(7, g->film_v[i]), TEX(8, g->air_v), TEX(9, g->solid_v),
                                      {.binding = 10, .sampler = g->sampler}, BUF(11, g->level[i])};
        g->group[SHADE_A + i] = bind(g, P_SHADE, 1, shade, 5);
    }
    WGPUBindGroupEntry fly[] = {BUF(0, g->drops)}, land[] = {BUF(1, g->drops)};
    g->group[DROPS] = bind(g, P_DROPS, 1, fly, 1);
    g->group[STAMP_A] = bind(g, P_STAMP, 1, land, 1);
    g->group[AIR] = bind(g, P_AIR, 1, land, 1);
    return !g->broken;
}

static int make_pipes(Gore *g) {
    WGPUShaderSourceWGSL src = {.chain = {.sType = WGPUSType_ShaderSourceWGSL}, .code = sv(SHADER)};
    WGPUShaderModuleDescriptor md = {.nextInChain = &src.chain};
    WGPUShaderModule m = wgpuDeviceCreateShaderModule(g->device, &md);
    if (!m || g->broken) return 0;
    const char *kernels[] = {"drops", "flow", "pool"};
    for (int i = 0; i < 3; i++) {
        WGPUComputePipelineDescriptor d = {.compute = {.module = m, .entryPoint = sv(kernels[i])}};
        g->compute[i] = wgpuDeviceCreateComputePipeline(g->device, &d);
    }
    const char *vs[] = {"stamp_vs", "air_vs", "full_vs"}, *fs[] = {"stamp_fs", "air_fs", "shade_fs"};
    const WGPUTextureFormat fmt[] = {WGPUTextureFormat_RGBA16Float, WGPUTextureFormat_R16Float, WGPUTextureFormat_RGBA8Unorm};
    const WGPUBlendComponent add = {WGPUBlendOperation_Add, WGPUBlendFactor_One, WGPUBlendFactor_One};
    const WGPUBlendState blend = {add, add};
    for (int i = 0; i < 3; i++) {
        WGPUColorTargetState t = {.format = fmt[i], .blend = i < 2 ? &blend : NULL, .writeMask = WGPUColorWriteMask_All};
        WGPUFragmentState f = {.module = m, .entryPoint = sv(fs[i]), .targetCount = 1, .targets = &t};
        WGPURenderPipelineDescriptor d = {
            .vertex = {.module = m, .entryPoint = sv(vs[i])},
            .primitive = {.topology = WGPUPrimitiveTopology_TriangleList},
            .multisample = {.count = 1, .mask = 0xffffffffu}, .fragment = &f};
        g->render[i] = wgpuDeviceCreateRenderPipeline(g->device, &d);
    }
    wgpuShaderModuleRelease(m);
    if (g->broken) return 0;
    WGPUSamplerDescriptor s = {
        .addressModeU = WGPUAddressMode_ClampToEdge, .addressModeV = WGPUAddressMode_ClampToEdge,
        .addressModeW = WGPUAddressMode_ClampToEdge, .magFilter = WGPUFilterMode_Linear,
        .minFilter = WGPUFilterMode_Linear, .lodMaxClamp = 32, .maxAnisotropy = 1};
    g->sampler = wgpuDeviceCreateSampler(g->device, &s);
    g->params = buffer(g, sizeof(GoreParams), WGPUBufferUsage_Uniform);
    g->drops = buffer(g, GORE_DROPS * sizeof(GoreDrop), WGPUBufferUsage_Storage);
    WGPUBindGroupEntry p[] = {BUF(0, g->params)};
    // The drawing of a landed drop needs P only in its vertex stage; every pipeline still has it.
    for (int i = 0; i < PIPES; i++) g->frame[i] = bind(g, i, 0, p, 1);
    return !g->broken;
}

void gore_close(uint64_t handle) {
    Gore *g = (Gore *)(uintptr_t)handle;
    if (!g) return;
    free_sized(g);
    for (int i = 0; i < PIPES; i++) DROP(wgpuBindGroupRelease, g->frame[i]);
    for (int i = 0; i < 3; i++) {
        DROP(wgpuComputePipelineRelease, g->compute[i]);
        DROP(wgpuRenderPipelineRelease, g->render[i]);
    }
    DROP(wgpuSamplerRelease, g->sampler);
    DROP(wgpuBufferRelease, g->params);
    DROP(wgpuBufferRelease, g->drops);
    DROP(wgpuQueueRelease, g->queue);
    DROP(wgpuDeviceRelease, g->device);
    DROP(wgpuAdapterRelease, g->adapter);
    DROP(wgpuInstanceRelease, g->instance);
    free(g);
}

static int size_ok(uint32_t w, uint32_t h, uint32_t tw, uint32_t th) {
    return w >= 8 && h >= 8 && tw >= 8 && th >= 8 && w <= GORE_MAX_SIDE && h <= GORE_MAX_SIDE &&
           tw <= GORE_MAX_SIDE && th <= GORE_MAX_SIDE;
}

uint64_t gore_open(uint32_t w, uint32_t h, uint32_t tw, uint32_t th) {
    if (!size_ok(w, h, tw, th)) return 0;
    Gore *g = calloc(1, sizeof *g);
    if (!g) return 0;
    g->instance = wgpuCreateInstance(NULL);
    if (g->instance) {
        WGPURequestAdapterCallbackInfo cb = {.mode = WGPUCallbackMode_AllowProcessEvents, .callback = on_adapter, .userdata1 = &g->adapter};
        wgpuInstanceRequestAdapter(g->instance, NULL, cb);
        wgpuInstanceProcessEvents(g->instance);
    }
    if (g->adapter) {
        WGPURequestDeviceCallbackInfo cb = {.mode = WGPUCallbackMode_AllowProcessEvents, .callback = on_device, .userdata1 = &g->device};
        WGPUDeviceDescriptor d = {.uncapturedErrorCallbackInfo = {.callback = on_error, .userdata1 = g}};
        wgpuAdapterRequestDevice(g->adapter, &d, cb);
        wgpuInstanceProcessEvents(g->instance);
    }
    if (g->device) g->queue = wgpuDeviceGetQueue(g->device);
    if (!g->queue || !make_pipes(g) || !make_sized(g, w, h, tw, th)) {
        gore_close((uint64_t)(uintptr_t)g);
        return 0;
    }
    return (uint64_t)(uintptr_t)g;
}

uint64_t gore_resize(uint64_t handle, uint32_t w, uint32_t h, uint32_t tw, uint32_t th) {
    Gore *g = (Gore *)(uintptr_t)handle;
    if (!g || g->broken || !size_ok(w, h, tw, th)) return 0;
    if (w == g->w && h == g->h && tw == g->tw && th == g->th) return 1;
    WGPUTexture old = g->film[g->at];
    WGPUBuffer pool = g->level[g->at];
    const uint32_t cw = w < g->w ? w : g->w, ch = h < g->h ? h : g->h;
    wgpuTextureAddRef(old);
    wgpuBufferAddRef(pool);
    free_sized(g);
    int ok = make_sized(g, w, h, tw, th);
    WGPUCommandEncoder e = wgpuDeviceCreateCommandEncoder(g->device, NULL);
    WGPUTexelCopyTextureInfo from = {.texture = old}, to = {.texture = g->film[0]};
    WGPUExtent3D size = {cw, ch, 1};
    wgpuCommandEncoderCopyTextureToTexture(e, &from, &to, &size);
    wgpuCommandEncoderCopyBufferToBuffer(e, pool, 0, g->level[0], 0, cw * 8ull);
    WGPUCommandBuffer c = wgpuCommandEncoderFinish(e, NULL);
    wgpuQueueSubmit(g->queue, 1, &c);
    wgpuCommandBufferRelease(c);
    wgpuCommandEncoderRelease(e);
    wgpuTextureRelease(old);
    wgpuBufferRelease(pool);
    return ok && !g->broken;
}

void gore_emit(uint64_t handle, const GoreDrop *drops, size_t n) {
    Gore *g = (Gore *)(uintptr_t)handle;
    if (!g || g->broken || !drops) return;
    if (n > GORE_DROPS) drops += n - GORE_DROPS, n = GORE_DROPS;
    while (n) {
        size_t run = GORE_DROPS - g->next < n ? GORE_DROPS - g->next : n;
        wgpuQueueWriteBuffer(g->queue, g->drops, g->next * sizeof *drops, drops, run * sizeof *drops);
        g->next = (g->next + (uint32_t)run) % GORE_DROPS;
        drops += run, n -= run;
    }
}

uint64_t gore_mask(uint64_t handle, const uint8_t *mask, size_t n) {
    Gore *g = (Gore *)(uintptr_t)handle;
    if (!g || g->broken || !mask || n != (size_t)g->w * g->h) return 0;
    WGPUTexelCopyTextureInfo to = {.texture = g->solid};
    WGPUTexelCopyBufferLayout l = {.bytesPerRow = g->w, .rowsPerImage = g->h};
    WGPUExtent3D size = {g->w, g->h, 1};
    wgpuQueueWriteTexture(g->queue, &to, mask, n, &l, &size);
    return 1;
}

static WGPURenderPassEncoder draw_into(WGPUCommandEncoder e, WGPUTextureView v, WGPULoadOp load) {
    WGPURenderPassColorAttachment c = {.view = v, .depthSlice = WGPU_DEPTH_SLICE_UNDEFINED, .loadOp = load, .storeOp = WGPUStoreOp_Store};
    WGPURenderPassDescriptor d = {.colorAttachmentCount = 1, .colorAttachments = &c};
    return wgpuCommandEncoderBeginRenderPass(e, &d);
}

static void submit(Gore *g, WGPUCommandEncoder e) {
    WGPUCommandBuffer c = wgpuCommandEncoderFinish(e, NULL);
    if (c) {
        wgpuQueueSubmit(g->queue, 1, &c);
        wgpuCommandBufferRelease(c);
    }
    wgpuCommandEncoderRelease(e);
}

void gore_clear(uint64_t handle) {
    Gore *g = (Gore *)(uintptr_t)handle;
    if (!g || g->broken) return;
    WGPUCommandEncoder e = wgpuDeviceCreateCommandEncoder(g->device, NULL);
    for (int i = 0; i < 2; i++) {
        WGPURenderPassEncoder r = draw_into(e, g->film_v[i], WGPULoadOp_Clear);
        wgpuRenderPassEncoderEnd(r);
        wgpuRenderPassEncoderRelease(r);
        wgpuCommandEncoderClearBuffer(e, g->level[i], 0, WGPU_WHOLE_SIZE);
    }
    wgpuCommandEncoderClearBuffer(e, g->drops, 0, WGPU_WHOLE_SIZE);
    submit(g, e);
}

static void compute(Gore *g, WGPUComputePassEncoder c, int pipe, int group, uint32_t x, uint32_t y) {
    wgpuComputePassEncoderSetPipeline(c, g->compute[pipe]);
    wgpuComputePassEncoderSetBindGroup(c, 0, g->frame[pipe], 0, NULL);
    wgpuComputePassEncoderSetBindGroup(c, 1, g->group[group], 0, NULL);
    wgpuComputePassEncoderDispatchWorkgroups(c, x, y, 1);
}

static void quads(Gore *g, WGPUCommandEncoder e, WGPUTextureView v, WGPULoadOp load, int pipe, int group, uint32_t verts, uint32_t n) {
    WGPURenderPassEncoder r = draw_into(e, v, load);
    wgpuRenderPassEncoderSetPipeline(r, g->render[pipe - 3]);
    wgpuRenderPassEncoderSetBindGroup(r, 0, g->frame[pipe], 0, NULL);
    wgpuRenderPassEncoderSetBindGroup(r, 1, g->group[group], 0, NULL);
    wgpuRenderPassEncoderDraw(r, verts, n, 0, 0);
    wgpuRenderPassEncoderEnd(r);
    wgpuRenderPassEncoderRelease(r);
}

/* Moves the droplets, the film and the pool on. */
static void run(Gore *g, WGPUCommandEncoder e, uint32_t substeps) {
    WGPUComputePassEncoder c = wgpuCommandEncoderBeginComputePass(e, NULL);
    compute(g, c, P_DROPS, DROPS, GORE_DROPS / 64, 1);
    wgpuComputePassEncoderEnd(c);
    wgpuComputePassEncoderRelease(c);
    quads(g, e, g->film_v[g->at], WGPULoadOp_Load, P_STAMP, STAMP_A, 6, GORE_DROPS);
    c = wgpuCommandEncoderBeginComputePass(e, NULL);
    for (uint32_t i = 0; i < substeps; i++) {
        compute(g, c, P_FLOW, FLOW_A + (int)g->at, (g->w + 7) / 8, (g->h + 7) / 8);
        compute(g, c, P_POOL, POOL_A + (int)g->at, (g->w + 63) / 64, 1);
        g->at ^= 1u;
    }
    wgpuComputePassEncoderEnd(c);
    wgpuComputePassEncoderRelease(c);
    quads(g, e, g->air_v, WGPULoadOp_Clear, P_AIR, AIR, 6, GORE_DROPS);
}

uint64_t gore_frame(uint64_t handle, const GoreParams *params, uint32_t substeps) {
    Gore *g = (Gore *)(uintptr_t)handle;
    if (!g || g->broken || !params) return 0;
    wgpuQueueWriteBuffer(g->queue, g->params, 0, params, sizeof *params);
    WGPUCommandEncoder e = wgpuDeviceCreateCommandEncoder(g->device, NULL);
    if (substeps) run(g, e, substeps);
    quads(g, e, g->target_v, WGPULoadOp_Clear, P_SHADE, SHADE_A + (int)g->at, 3, 1);
    submit(g, e);
    return !g->broken;
}

uint64_t gore_texture(uint64_t handle) { (void)handle; return 0; }

uint64_t gore_read(uint64_t handle, uint8_t *out, size_t n) {
    Gore *g = (Gore *)(uintptr_t)handle;
    if (!g || g->broken || !out || n != (size_t)g->tw * g->th * 4u) return 0;
    const uint32_t row = pitch(g->tw);
    WGPUCommandEncoder e = wgpuDeviceCreateCommandEncoder(g->device, NULL);
    WGPUTexelCopyTextureInfo from = {.texture = g->target};
    WGPUTexelCopyBufferInfo to = {.layout = {.bytesPerRow = row, .rowsPerImage = g->th}, .buffer = g->readback};
    WGPUExtent3D size = {g->tw, g->th, 1};
    wgpuCommandEncoderCopyTextureToBuffer(e, &from, &to, &size);
    submit(g, e);
    int done = 0;
    WGPUBufferMapCallbackInfo cb = {.mode = WGPUCallbackMode_AllowProcessEvents, .callback = on_map, .userdata1 = &done};
    wgpuBufferMapAsync(g->readback, WGPUMapMode_Read, 0, (size_t)row * g->th, cb);
    while (!done && !g->broken) wgpuDevicePoll(g->device, 1, NULL);
    if (done != 1) return 0;
    const uint8_t *src = wgpuBufferGetConstMappedRange(g->readback, 0, (size_t)row * g->th);
    for (uint32_t y = 0; src && y < g->th; y++) memcpy(out + (size_t)y * g->tw * 4u, src + (size_t)y * row, g->tw * 4u);
    wgpuBufferUnmap(g->readback);
    return src != NULL;
}

#elif !defined(__APPLE__)
uint64_t gore_open(uint32_t w, uint32_t h, uint32_t tw, uint32_t th) { (void)w, (void)h, (void)tw, (void)th; return 0; }
void gore_close(uint64_t g) { (void)g; }
uint64_t gore_resize(uint64_t g, uint32_t w, uint32_t h, uint32_t tw, uint32_t th) { (void)g, (void)w, (void)h, (void)tw, (void)th; return 0; }
void gore_emit(uint64_t g, const GoreDrop *d, size_t n) { (void)g, (void)d, (void)n; }
uint64_t gore_mask(uint64_t g, const uint8_t *m, size_t n) { (void)g, (void)m, (void)n; return 0; }
void gore_clear(uint64_t g) { (void)g; }
uint64_t gore_frame(uint64_t g, const GoreParams *p, uint32_t s) { (void)g, (void)p, (void)s; return 0; }
uint64_t gore_texture(uint64_t g) { (void)g; return 0; }
uint64_t gore_read(uint64_t g, uint8_t *o, size_t n) { (void)g, (void)o, (void)n; return 0; }
#endif
