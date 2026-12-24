// The simulation on Metal (macOS). Same passes as gore_wgpu.c, from the same shader: gore_metal.h
// is gore.wgsl translated by scripts/shaders.sh, which also lists the argument slots used below.
#include "gore.h"

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdatomic.h>
#include <string.h>

#include "gore_metal.h"

enum { DROPS, FLOW, POOL };
enum { STAMP, AIR, SHADE };
enum { TARGETS = 3 };

static char g_error[512];

static void note(NSString *what) {
    strlcpy(g_error, what.UTF8String ?: "unknown", sizeof g_error);
}

size_t gore_error(uint8_t *out, size_t n) {
    size_t len = strlen(g_error);
    if (out && n) memcpy(out, g_error, len < n ? len : n);
    return len;
}

@interface Gore : NSObject {
@public
    id<MTLDevice> device;
    id<MTLCommandQueue> queue;
    id<MTLComputePipelineState> compute[3];
    id<MTLRenderPipelineState> render[3];
    id<MTLSamplerState> sampler;
    id<MTLBuffer> drops, level[2];
    id<MTLTexture> film[2], solid, air;
    // The window samples one of these while the next frame is drawn into another.
    id<MTLTexture> target[TARGETS], shown[TARGETS];
    id<MTLCommandBuffer> last;
    NSMutableData *pending;
    NSData *mask;
    uint32_t w, h, tw, th, next, at, turn;
    // Index of the newest target the GPU has finished, or -1.
    _Atomic int ready;
}
@end

@implementation Gore
@end

static Gore *gore(uint64_t handle) { return (__bridge Gore *)(void *)(uintptr_t)handle; }

static id<MTLTexture> texture(Gore *g, uint32_t w, uint32_t h, MTLPixelFormat f, MTLTextureUsage usage, MTLStorageMode mode) {
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:f width:w height:h mipmapped:NO];
    d.usage = usage;
    d.storageMode = mode;
    return [g->device newTextureWithDescriptor:d];
}

static id<MTLRenderCommandEncoder> draw_into(id<MTLCommandBuffer> c, id<MTLTexture> t, MTLLoadAction load) {
    MTLRenderPassDescriptor *d = [MTLRenderPassDescriptor renderPassDescriptor];
    d.colorAttachments[0].texture = t;
    d.colorAttachments[0].loadAction = load;
    d.colorAttachments[0].storeAction = MTLStoreActionStore;
    return [c renderCommandEncoderWithDescriptor:d];
}

static void wipe(Gore *g, id<MTLCommandBuffer> c, bool with_drops) {
    for (int i = 0; i < 2; i++) [draw_into(c, g->film[i], MTLLoadActionClear) endEncoding];
    id<MTLBlitCommandEncoder> b = [c blitCommandEncoder];
    for (int i = 0; i < 2; i++) [b fillBuffer:g->level[i] range:NSMakeRange(0, g->level[i].length) value:0];
    if (with_drops) [b fillBuffer:g->drops range:NSMakeRange(0, g->drops.length) value:0];
    [b endEncoding];
}

static bool make_sized(Gore *g, uint32_t w, uint32_t h, uint32_t tw, uint32_t th) {
    const MTLTextureUsage film = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite | MTLTextureUsageRenderTarget;
    const MTLTextureUsage drawn = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
    const MTLStorageMode cpu = g->device.hasUnifiedMemory ? MTLStorageModeShared : MTLStorageModeManaged;
    g->w = w, g->h = h, g->tw = tw, g->th = th, g->at = 0, g->turn = 0;
    atomic_store(&g->ready, -1);
    bool ok = true;
    for (int i = 0; i < 2; i++) {
        g->film[i] = texture(g, w, h, MTLPixelFormatRGBA16Float, film, MTLStorageModePrivate);
        g->level[i] = [g->device newBufferWithLength:w * 8u options:MTLResourceStorageModePrivate];
        ok = ok && g->film[i] && g->level[i];
    }
    g->solid = texture(g, w, h, MTLPixelFormatR8Unorm, MTLTextureUsageShaderRead, cpu);
    g->air = texture(g, w, h, MTLPixelFormatR16Float, drawn, MTLStorageModePrivate);
    ok = ok && g->solid && g->air;
    for (int i = 0; i < TARGETS && ok; i++) {
        g->target[i] = texture(g, tw, th, MTLPixelFormatRGBA8Unorm, drawn | MTLTextureUsagePixelFormatView, MTLStorageModePrivate);
        // The shader writes sRGB values; the window samples expecting them decoded.
        g->shown[i] = [g->target[i] newTextureViewWithPixelFormat:MTLPixelFormatRGBA8Unorm_sRGB];
        ok = g->target[i] && g->shown[i];
    }
    if (!ok) {
        note(@"out of texture memory");
        return false;
    }
    NSMutableData *blank = [NSMutableData dataWithLength:(NSUInteger)w * h];
    [g->solid replaceRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0 withBytes:blank.bytes bytesPerRow:w];
    return true;
}

static bool make_pipes(Gore *g) {
    NSError *e = nil;
    MTLCompileOptions *o = [MTLCompileOptions new];
    o.languageVersion = MTLLanguageVersion2_4;
    id<MTLLibrary> lib = [g->device newLibraryWithSource:@(GORE_METAL) options:o error:&e];
    if (!lib) {
        note([NSString stringWithFormat:@"shader: %@", e.localizedDescription]);
        return false;
    }
    NSString *const kernels[] = {@"drops", @"flow", @"pool"};
    for (int i = 0; i < 3; i++) {
        id<MTLFunction> f = [lib newFunctionWithName:kernels[i]];
        if (f) g->compute[i] = [g->device newComputePipelineStateWithFunction:f error:&e];
        if (!g->compute[i]) {
            note([NSString stringWithFormat:@"%@: %@", kernels[i], e.localizedDescription]);
            return false;
        }
    }
    NSString *const vs[] = {@"stamp_vs", @"air_vs", @"full_vs"}, *const fs[] = {@"stamp_fs", @"air_fs", @"shade_fs"};
    const MTLPixelFormat fmt[] = {MTLPixelFormatRGBA16Float, MTLPixelFormatR16Float, MTLPixelFormatRGBA8Unorm};
    for (int i = 0; i < 3; i++) {
        MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new];
        d.vertexFunction = [lib newFunctionWithName:vs[i]];
        d.fragmentFunction = [lib newFunctionWithName:fs[i]];
        d.colorAttachments[0].pixelFormat = fmt[i];
        if (i < 2) {
            d.colorAttachments[0].blendingEnabled = YES;
            d.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorOne;
            d.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
            d.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOne;
            d.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOne;
        }
        if (d.vertexFunction && d.fragmentFunction) g->render[i] = [g->device newRenderPipelineStateWithDescriptor:d error:&e];
        if (!g->render[i]) {
            note([NSString stringWithFormat:@"%@: %@", fs[i], e.localizedDescription]);
            return false;
        }
    }
    MTLSamplerDescriptor *s = [MTLSamplerDescriptor new];
    s.minFilter = s.magFilter = MTLSamplerMinMagFilterLinear;
    g->sampler = [g->device newSamplerStateWithDescriptor:s];
    g->drops = [g->device newBufferWithLength:GORE_DROPS * sizeof(GoreDrop) options:MTLResourceStorageModePrivate];
    return g->sampler && g->drops;
}

static bool size_ok(uint32_t w, uint32_t h, uint32_t tw, uint32_t th) {
    return w >= 8 && h >= 8 && tw >= 8 && th >= 8 && w <= GORE_MAX_SIDE && h <= GORE_MAX_SIDE &&
           tw <= GORE_MAX_SIDE && th <= GORE_MAX_SIDE;
}

uint64_t gore_open(uint32_t w, uint32_t h, uint32_t tw, uint32_t th) {
    @autoreleasepool {
        if (!size_ok(w, h, tw, th)) return 0;
        Gore *g = [Gore new];
        // The same device as the window's: a texture cannot cross devices.
        g->device = MTLCreateSystemDefaultDevice();
        g->queue = [g->device newCommandQueue];
        g->pending = [NSMutableData new];
        if (!g->queue) {
            note(@"no Metal device");
            return 0;
        }
        if (!make_pipes(g) || !make_sized(g, w, h, tw, th)) return 0;
        id<MTLCommandBuffer> c = [g->queue commandBuffer];
        wipe(g, c, true);
        [c commit];
        return (uint64_t)(uintptr_t)CFBridgingRetain(g);
    }
}

void gore_close(uint64_t handle) {
    @autoreleasepool {
        if (!handle) return;
        Gore *g = CFBridgingRelease((void *)(uintptr_t)handle);
        [g->last waitUntilCompleted];
    }
}

uint64_t gore_resize(uint64_t handle, uint32_t w, uint32_t h, uint32_t tw, uint32_t th) {
    @autoreleasepool {
        Gore *g = gore(handle);
        if (!g || !size_ok(w, h, tw, th)) return 0;
        if (w == g->w && h == g->h && tw == g->tw && th == g->th) return 1;
        id<MTLTexture> film = g->film[g->at];
        id<MTLBuffer> pool = g->level[g->at];
        const uint32_t cw = MIN(w, g->w), ch = MIN(h, g->h);
        // A frame still in flight would mark a target of the old size as ready.
        [g->last waitUntilCompleted];
        if (!make_sized(g, w, h, tw, th)) return 0;
        id<MTLCommandBuffer> c = [g->queue commandBuffer];
        wipe(g, c, false);
        id<MTLBlitCommandEncoder> b = [c blitCommandEncoder];
        [b copyFromTexture:film sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0, 0, 0) sourceSize:MTLSizeMake(cw, ch, 1)
                 toTexture:g->film[0] destinationSlice:0 destinationLevel:0 destinationOrigin:MTLOriginMake(0, 0, 0)];
        [b copyFromBuffer:pool sourceOffset:0 toBuffer:g->level[0] destinationOffset:0 size:cw * 8u];
        [b endEncoding];
        [c commit];
        return 1;
    }
}

void gore_emit(uint64_t handle, const GoreDrop *drops, size_t n) {
    @autoreleasepool {
        Gore *g = gore(handle);
        if (g && drops && n) [g->pending appendBytes:drops length:n * sizeof *drops];
    }
}

uint64_t gore_mask(uint64_t handle, const uint8_t *mask, size_t n) {
    @autoreleasepool {
        Gore *g = gore(handle);
        if (!g || !mask || n != (size_t)g->w * g->h) return 0;
        g->mask = [NSData dataWithBytes:mask length:n];
        return 1;
    }
}

void gore_clear(uint64_t handle) {
    @autoreleasepool {
        Gore *g = gore(handle);
        if (!g) return;
        g->pending.length = 0;
        id<MTLCommandBuffer> c = [g->queue commandBuffer];
        wipe(g, c, true);
        [c commit];
    }
}

static void upload(Gore *g, id<MTLCommandBuffer> c) {
    size_t n = g->pending.length / sizeof(GoreDrop);
    if (!n && !g->mask) return;
    id<MTLBlitCommandEncoder> b = [c blitCommandEncoder];
    if (n) {
        size_t skip = n > GORE_DROPS ? n - GORE_DROPS : 0;
        n -= skip;
        id<MTLBuffer> from = [g->device newBufferWithBytes:(const GoreDrop *)g->pending.bytes + skip
                                                    length:n * sizeof(GoreDrop) options:MTLResourceStorageModeShared];
        for (size_t done = 0; from && done < n;) {
            size_t run = MIN(GORE_DROPS - g->next, n - done);
            [b copyFromBuffer:from sourceOffset:done * sizeof(GoreDrop) toBuffer:g->drops destinationOffset:g->next * sizeof(GoreDrop) size:run * sizeof(GoreDrop)];
            g->next = (g->next + (uint32_t)run) % GORE_DROPS;
            done += run;
        }
        g->pending.length = 0;
    }
    if (g->mask) {
        // Buffer-to-texture copies need no row alignment beyond the texel's for a one-byte format.
        id<MTLBuffer> from = [g->device newBufferWithBytes:g->mask.bytes length:g->mask.length options:MTLResourceStorageModeShared];
        if (from)
            [b copyFromBuffer:from sourceOffset:0 sourceBytesPerRow:g->w sourceBytesPerImage:g->mask.length sourceSize:MTLSizeMake(g->w, g->h, 1)
                    toTexture:g->solid destinationSlice:0 destinationLevel:0 destinationOrigin:MTLOriginMake(0, 0, 0)];
        g->mask = nil;
    }
    [b endEncoding];
}

static void quads(Gore *g, id<MTLCommandBuffer> c, id<MTLTexture> t, MTLLoadAction load, int pipe, const GoreParams *p) {
    id<MTLRenderCommandEncoder> r = draw_into(c, t, load);
    [r setRenderPipelineState:g->render[pipe]];
    [r setVertexBytes:p length:sizeof *p atIndex:0];
    [r setFragmentBytes:p length:sizeof *p atIndex:0];
    if (pipe == SHADE) {
        [r setFragmentTexture:g->film[g->at] atIndex:0];
        [r setFragmentTexture:g->air atIndex:1];
        [r setFragmentTexture:g->solid atIndex:2];
        [r setFragmentBuffer:g->level[g->at] offset:0 atIndex:2];
        [r setFragmentSamplerState:g->sampler atIndex:0];
        [r drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    } else {
        [r setVertexBuffer:g->drops offset:0 atIndex:1];
        [r drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:6 instanceCount:GORE_DROPS];
    }
    [r endEncoding];
}

uint64_t gore_frame(uint64_t handle, const GoreParams *params, uint32_t substeps) {
    @autoreleasepool {
        Gore *g = gore(handle);
        if (!g || !params) return 0;
        id<MTLCommandBuffer> c = [g->queue commandBuffer];
        if (!c) return 0;
        upload(g, c);
        id<MTLComputeCommandEncoder> k = [c computeCommandEncoder];
        [k setComputePipelineState:g->compute[DROPS]];
        [k setBytes:params length:sizeof *params atIndex:0];
        [k setBuffer:g->drops offset:0 atIndex:1];
        [k dispatchThreadgroups:MTLSizeMake(GORE_DROPS / 64, 1, 1) threadsPerThreadgroup:MTLSizeMake(64, 1, 1)];
        [k endEncoding];
        quads(g, c, g->film[g->at], MTLLoadActionLoad, STAMP, params);
        k = [c computeCommandEncoder];
        [k setBytes:params length:sizeof *params atIndex:0];
        [k setTexture:g->solid atIndex:1];
        for (uint32_t i = 0; i < substeps; i++) {
            [k setTexture:g->film[g->at] atIndex:0];
            [k setTexture:g->film[g->at ^ 1u] atIndex:2];
            [k setBuffer:g->level[g->at] offset:0 atIndex:2];
            [k setBuffer:g->level[g->at ^ 1u] offset:0 atIndex:3];
            [k setComputePipelineState:g->compute[FLOW]];
            [k dispatchThreadgroups:MTLSizeMake((g->w + 7) / 8, (g->h + 7) / 8, 1) threadsPerThreadgroup:MTLSizeMake(8, 8, 1)];
            [k setComputePipelineState:g->compute[POOL]];
            [k dispatchThreadgroups:MTLSizeMake((g->w + 63) / 64, 1, 1) threadsPerThreadgroup:MTLSizeMake(64, 1, 1)];
            g->at ^= 1u;
        }
        [k endEncoding];
        quads(g, c, g->air, MTLLoadActionClear, AIR, params);
        const int turn = (int)g->turn;
        quads(g, c, g->target[turn], MTLLoadActionClear, SHADE, params);
        g->turn = (g->turn + 1u) % TARGETS;
        [c addCompletedHandler:^(id<MTLCommandBuffer> done) {
            if (done.status == MTLCommandBufferStatusCompleted) atomic_store(&g->ready, turn);
            else note([NSString stringWithFormat:@"gpu: %@", done.error.localizedDescription]);
        }];
        [c commit];
        g->last = c;
        return 1;
    }
}

uint64_t gore_texture(uint64_t handle) {
    Gore *g = gore(handle);
    if (!g) return 0;
    const int ready = atomic_load(&g->ready);
    return ready < 0 ? 0 : (uint64_t)(uintptr_t)(__bridge void *)g->shown[ready];
}

uint64_t gore_read(uint64_t handle, uint8_t *out, size_t n) {
    @autoreleasepool {
        Gore *g = gore(handle);
        if (!g || !out || !g->last || n != (size_t)g->tw * g->th * 4u) return 0;
        const NSUInteger row = ((NSUInteger)g->tw * 4u + 255u) & ~(NSUInteger)255u;
        id<MTLBuffer> to = [g->device newBufferWithLength:row * g->th options:MTLResourceStorageModeShared];
        id<MTLCommandBuffer> c = [g->queue commandBuffer];
        id<MTLBlitCommandEncoder> b = [c blitCommandEncoder];
        [b copyFromTexture:g->target[(g->turn + TARGETS - 1u) % TARGETS] sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0, 0, 0)
                sourceSize:MTLSizeMake(g->tw, g->th, 1) toBuffer:to destinationOffset:0 destinationBytesPerRow:row destinationBytesPerImage:row * g->th];
        [b endEncoding];
        [c commit];
        [c waitUntilCompleted];
        if (!to || c.status != MTLCommandBufferStatusCompleted) return 0;
        for (uint32_t y = 0; y < g->th; y++) memcpy(out + (size_t)y * g->tw * 4u, (const uint8_t *)to.contents + y * row, g->tw * 4u);
        return 1;
    }
}
