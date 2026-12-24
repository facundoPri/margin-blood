// Runs the app's shaders on WebGPU. gore/native/gore.wgsl is the file the app compiles; this does
// what gore/metal.blood does with it on a Mac.
import url from '../../../gore/native/gore.wgsl?url';
import { DROP_BYTES, PARAM_BYTES } from './engine';

const DROPS = 4096;

export async function openGore(canvas: HTMLCanvasElement) {
  const adapter = await navigator.gpu?.requestAdapter();
  const context = canvas.getContext('webgpu');
  if (!adapter || !context) return null;
  const device = await adapter.requestDevice();
  const module = device.createShaderModule({ code: await (await fetch(url)).text() });

  const format = navigator.gpu.getPreferredCanvasFormat();

  const add: GPUBlendComponent = { operation: 'add', srcFactor: 'one', dstFactor: 'one' };
  // The shader's alpha is straight and a canvas wants it multiplied in: blending does that.
  const over: GPUBlendState = {
    color: { operation: 'add', srcFactor: 'src-alpha', dstFactor: 'zero' },
    alpha: { operation: 'add', srcFactor: 'one', dstFactor: 'zero' },
  };
  const kernel = (entryPoint: string) => device.createComputePipelineAsync({ layout: 'auto', compute: { module, entryPoint } });
  const drawing = (vs: string, fs: string, format: GPUTextureFormat, blend: GPUBlendState) =>
    device.createRenderPipelineAsync({
      layout: 'auto',
      vertex: { module, entryPoint: vs },
      fragment: { module, entryPoint: fs, targets: [{ format, blend }] },
    });
  const [fly, flow, pool, stamp, air, shade] = await Promise.all([
    kernel('drops'), kernel('flow'), kernel('pool'),
    drawing('stamp_vs', 'stamp_fs', 'rgba16float', { color: add, alpha: add }),
    drawing('air_vs', 'air_fs', 'r16float', { color: add, alpha: add }),
    drawing('full_vs', 'shade_fs', format, over),
  ]);
  context.configure({ device, format, alphaMode: 'premultiplied' });

  const sampler = device.createSampler({ magFilter: 'linear', minFilter: 'linear' });
  const uniforms = device.createBuffer({ size: PARAM_BYTES, usage: GPUBufferUsage.UNIFORM | GPUBufferUsage.COPY_DST });
  const flying = device.createBuffer({ size: DROPS * DROP_BYTES, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_DST });
  type Pipe = GPUComputePipeline | GPURenderPipeline;
  const bind = (pipe: Pipe, group: number, entries: Record<number, GPUBindingResource>) =>
    device.createBindGroup({
      layout: pipe.getBindGroupLayout(group),
      entries: Object.entries(entries).map(([binding, resource]) => ({ binding: Number(binding), resource })),
    });
  const frame = new Map([fly, flow, pool, stamp, air, shade].map((pipe: Pipe) => [pipe, bind(pipe, 0, { 0: { buffer: uniforms } })]));
  const groups = {
    fly: bind(fly, 1, { 0: { buffer: flying } }),
    stamp: bind(stamp, 1, { 1: { buffer: flying } }),
    air: bind(air, 1, { 1: { buffer: flying } }),
  };

  function sized(w: number, h: number) {
    const texture = (format: GPUTextureFormat, usage: number) => device.createTexture({ size: [w, h], format, usage });
    const film = [0, 1].map(() => texture('rgba16float',
      GPUTextureUsage.STORAGE_BINDING | GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.RENDER_ATTACHMENT));
    const level = [0, 1].map(() => device.createBuffer({ size: w * 8, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_DST }));
    const solid = texture('r8unorm', GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.COPY_DST);
    const sky = texture('r16float', GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.RENDER_ATTACHMENT);
    const views = film.map((t) => t.createView());
    return {
      w, h, film, level, solid, sky, views, skyView: sky.createView(), at: 0,
      flow: [0, 1].map((i) => bind(flow, 1, { 2: views[i], 3: solid.createView(), 4: views[1 - i] })),
      pool: [0, 1].map((i) => bind(pool, 1, { 2: views[i], 3: solid.createView(), 5: { buffer: level[i] }, 6: { buffer: level[1 - i] } })),
      shade: [0, 1].map((i) => bind(shade, 1, { 7: views[i], 8: sky.createView(), 9: solid.createView(), 10: sampler, 11: { buffer: level[i] } })),
    };
  }
  let glass: ReturnType<typeof sized> | undefined;
  let next = 0;
  let lost = false;
  let queued = 0;
  let cost = 0;
  device.lost.then(() => { lost = true; });

  const into = (e: GPUCommandEncoder, view: GPUTextureView, loadOp: GPULoadOp) =>
    e.beginRenderPass({ colorAttachments: [{ view, loadOp, storeOp: 'store', clearValue: [0, 0, 0, 0] }] });
  function draw(e: GPUCommandEncoder, view: GPUTextureView, loadOp: GPULoadOp, pipe: GPURenderPipeline, group: GPUBindGroup, points: number, n: number) {
    const pass = into(e, view, loadOp);
    pass.setPipeline(pipe);
    pass.setBindGroup(0, frame.get(pipe)!);
    pass.setBindGroup(1, group);
    pass.draw(points, n);
    pass.end();
  }
  function run(pass: GPUComputePassEncoder, pipe: GPUComputePipeline, group: GPUBindGroup, x: number, y = 1) {
    pass.setPipeline(pipe);
    pass.setBindGroup(0, frame.get(pipe)!);
    pass.setBindGroup(1, group);
    pass.dispatchWorkgroups(x, y);
  }

  return {
    lost: () => lost,
    /** Two frames are waiting: a slow GPU should show slow blood, not old blood. */
    busy: () => queued > 1,
    /** Milliseconds a frame takes to come out, smoothed. */
    cost: () => cost,
    /** A clean film of `w` by `h` cells, drawn at the canvas' own size. */
    size(w: number, h: number) {
      if (glass) for (const old of [...glass.film, ...glass.level, glass.solid, glass.sky]) old.destroy();
      glass = sized(w, h);
    },
    /** Letters under the film, a byte of coverage per cell: blood clings to them. */
    letters(cover: Uint8Array<ArrayBuffer>) {
      if (glass) device.queue.writeTexture({ texture: glass.solid }, cover, { bytesPerRow: glass.w }, [glass.w, glass.h]);
    },
    throw(drops: Uint8Array) {
      for (let at = 0; at < drops.length;) {
        const n = Math.min(drops.length - at, (DROPS - next) * DROP_BYTES);
        device.queue.writeBuffer(flying, next * DROP_BYTES, drops.slice(at, at + n));
        next = (next + n / DROP_BYTES) % DROPS;
        at += n;
      }
    },
    frame(params: Uint8Array, substeps: number, clear: boolean) {
      if (!glass || lost) return;
      const g = glass;
      device.queue.writeBuffer(uniforms, 0, params.slice());
      const e = device.createCommandEncoder();
      if (clear) {
        for (const i of [0, 1]) {
          into(e, g.views[i], 'clear').end();
          e.clearBuffer(g.level[i]);
        }
        e.clearBuffer(flying);
      }
      let pass = e.beginComputePass();
      run(pass, fly, groups.fly, DROPS / 64);
      pass.end();
      draw(e, g.views[g.at], 'load', stamp, groups.stamp, 6, DROPS);
      pass = e.beginComputePass();
      for (let i = 0; i < substeps; i++) {
        run(pass, flow, g.flow[g.at], Math.ceil(g.w / 8), Math.ceil(g.h / 8));
        run(pass, pool, g.pool[g.at], Math.ceil(g.w / 64));
        g.at ^= 1;
      }
      pass.end();
      draw(e, g.skyView, 'clear', air, groups.air, 6, DROPS);
      draw(e, context.getCurrentTexture().createView(), 'clear', shade, g.shade[g.at], 3, 1);
      device.queue.submit([e.finish()]);
      queued++;
      const sent = performance.now();
      device.queue.onSubmittedWorkDone().then(() => {
        queued--;
        cost += (performance.now() - sent - cost) * 0.1;
      });
    },
  };
}

export type Gore = NonNullable<Awaited<ReturnType<typeof openGore>>>;
