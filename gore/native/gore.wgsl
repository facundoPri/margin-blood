// The blood simulation: one source for both GPU backends. Linux compiles this file with wgpu;
// macOS compiles gore.metal, which scripts/shaders.sh translates from it with naga.
//
// Per frame: `drops` flies the airborne droplets, `stamp` prints the ones that hit the glass into
// the film, `flow` (several substeps) runs the film down the glass, `pool` moves the liquid that
// gathered at the bottom, `air` draws what is still flying, and `shade` lights all of it.
//
// The film is a thin-film (lubrication) model on a vertical pane: flux grows with the cube of the
// thickness and stops under a pinning threshold, so drips, bulging heads and thin trails emerge
// from the equation; nothing animates them. Lengths are film cells (one per point), y grows down.

struct Params {
  size: vec4f,     // film w, film h, target w, target h
  clock: vec4f,    // dt of this substep, time in s, frame dt, target pixels per cell
  force: vec4f,    // gravity x, gravity y, pool acceleration x, viscosity (0..1)
  life: vec4f,     // drying per s, fading per s once dry, pool drain per s, max pool depth
  pointer: vec4f,  // x, y, velocity x, velocity y
  touch: vec4f,    // pointer radius (0 = off), wipe front y (< 0 = off), unused, droplet count
  look: vec4f,     // opacity, heartbeat 0..1, veins 0..1, legibility 0..1
  tone: vec4f,     // light theme 0/1, shock flash 0..1, pool on 0/1, unused
}

struct Drop {
  at: vec4f,       // x, y, velocity x, velocity y
  body: vec4f,     // height off the glass, its velocity, radius, state (0 dead, 1 flying, 2 landing)
}

@group(0) @binding(0) var<uniform> P: Params;

fn hash21(p: vec2f) -> f32 {
  var q = fract(vec3f(p.xyx) * 0.1031);
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}

fn noise(p: vec2f) -> f32 {
  let i = floor(p);
  let f = p - i;
  let u = f * f * (3.0 - 2.0 * f);
  let a = mix(hash21(i), hash21(i + vec2f(1.0, 0.0)), u.x);
  let b = mix(hash21(i + vec2f(0.0, 1.0)), hash21(i + vec2f(1.0, 1.0)), u.x);
  return mix(a, b, u.y);
}

fn fbm(p: vec2f) -> f32 {
  return noise(p) * 0.55 + noise(p * 2.13 + 7.7) * 0.29 + noise(p * 4.41 + 3.1) * 0.16;
}

// ---- drops: ballistic flight -------------------------------------------------------------------

@group(1) @binding(0) var<storage, read_write> flying: array<Drop>;

@compute @workgroup_size(64)
fn drops(@builtin(global_invocation_id) id: vec3u) {
  let i = id.x;
  if (i >= u32(P.touch.w)) { return; }
  var d = flying[i];
  if (d.body.w < 0.5) { return; }
  if (d.body.w > 1.5) {
    d.body.w = 0.0;
    flying[i] = d;
    return;
  }
  let dt = P.clock.z;
  let drag = exp(-dt * 1.1 / max(d.body.z, 0.6));
  d.at = vec4f(d.at.xy + d.at.zw * dt, d.at.zw * drag + P.force.xy * dt * 5.0);
  d.body.y -= 900.0 * dt;
  d.body.x += d.body.y * dt;
  if (d.body.x <= 0.0) { d.body.w = 2.0; }
  let out = d.at.xy - clamp(d.at.xy, vec2f(-80.0), P.size.xy + 80.0);
  if (dot(out, out) > 0.0) { d.body.w = 0.0; }
  flying[i] = d;
}

// ---- stamp and air: droplets as quads ------------------------------------------------------------

@group(1) @binding(1) var<storage, read> landed: array<Drop>;

struct Splat {
  @builtin(position) pos: vec4f,
  @location(0) q: vec2f,
  @location(1) @interpolate(flat) shape: vec4f,  // seed, thickness, stretch, speed 0..1
}

fn corner(v: u32) -> vec2f {
  let x = f32((v == 1u) || (v == 2u) || (v == 4u));
  let y = f32((v == 2u) || (v == 4u) || (v == 5u));
  return vec2f(x, y) * 2.0 - 1.0;
}

fn to_clip(p: vec2f) -> vec4f {
  let n = p / P.size.xy;
  return vec4f(n.x * 2.0 - 1.0, 1.0 - n.y * 2.0, 0.0, 1.0);
}

@vertex
fn stamp_vs(@builtin(vertex_index) v: u32, @builtin(instance_index) i: u32) -> Splat {
  let d = landed[i];
  var out: Splat;
  if (d.body.w < 1.5) {
    out.pos = vec4f(2.0, 2.0, 0.0, 1.0);
    return out;
  }
  let speed = length(d.at.zw);
  let along = select(vec2f(0.0, 1.0), d.at.zw / max(speed, 0.001), speed > 1.0);
  // A drop that lands at a grazing angle prints an ellipse: length / width = 1 / sin(angle).
  let sine = clamp(abs(d.body.y) / max(length(vec2f(speed, d.body.y)), 1.0), 0.22, 1.0);
  let stretch = 1.0 / sine;
  let spread = 1.5 + 0.35 * f32(d.body.z > 3.0);
  let r = d.body.z * spread;
  let q = corner(v) * vec2f(1.7, 1.7);
  let across = vec2f(-along.y, along.x);
  let p = d.at.xy + along * q.x * r * stretch + across * q.y * r;
  out.pos = to_clip(p);
  out.q = q;
  out.shape = vec4f(f32(i) * 1.618, 0.35 + 0.16 * d.body.z, stretch, clamp(speed / 900.0, 0.0, 1.0));
  return out;
}

@fragment
fn stamp_fs(in: Splat) -> @location(0) vec4f {
  let seed = in.shape.x;
  // Teardrop: the tail points the way the drop was going.
  var q = in.q;
  let tail = in.shape.w * smoothstep(0.0, 1.6, q.x);
  q.y *= 1.0 + tail * 2.6;
  q.x *= 1.0 - tail * 0.32;
  let angle = atan2(q.y, q.x);
  let ring = vec2f(cos(angle), sin(angle));
  let ragged = noise(ring * 2.3 + seed) * 0.34 + noise(ring * 6.5 + seed * 3.0) * (0.12 + 0.3 * in.shape.w);
  let d = length(q) / (0.78 + ragged);
  if (d >= 1.0) { discard; }
  let dome = sqrt(1.0 - d * d);
  let rim = smoothstep(0.62, 0.9, d) * (1.0 - smoothstep(0.9, 1.0, d));
  let h = in.shape.y * (dome * 0.85 + rim * 0.4);
  return vec4f(h, h, 0.0, 0.0);
}

@vertex
fn air_vs(@builtin(vertex_index) v: u32, @builtin(instance_index) i: u32) -> Splat {
  let d = landed[i];
  var out: Splat;
  if (d.body.w < 0.5 || d.body.w > 1.5) {
    out.pos = vec4f(2.0, 2.0, 0.0, 1.0);
    return out;
  }
  let speed = length(d.at.zw);
  let along = select(vec2f(0.0, 1.0), d.at.zw / max(speed, 0.001), speed > 1.0);
  let r = d.body.z * (1.0 + d.body.x * 0.006);
  let stretch = 1.0 + min(speed * 0.0016, 1.6);
  let q = corner(v);
  let p = d.at.xy + along * q.x * r * stretch + vec2f(-along.y, along.x) * q.y * r / sqrt(stretch);
  out.pos = to_clip(p);
  out.q = q;
  out.shape = vec4f(0.0, 1.4 / (1.0 + d.body.x * 0.004), 1.0, 0.0);
  return out;
}

@fragment
fn air_fs(in: Splat) -> @location(0) vec4f {
  let d = dot(in.q, in.q);
  if (d >= 1.0) { discard; }
  return vec4f(in.shape.y * sqrt(1.0 - d), 0.0, 0.0, 0.0);
}

// ---- flow: the film runs down the glass ------------------------------------------------------------
// film.r thickness, film.g thickness * wetness, film.b dried pigment left behind.

@group(1) @binding(2) var film_in: texture_2d<f32>;
@group(1) @binding(3) var solid: texture_2d<f32>;
@group(1) @binding(4) var film_out: texture_storage_2d<rgba16float, write>;

struct Cell { h: f32, wet: f32, stain: f32, grip: f32 }

fn cell(at: vec2i) -> Cell {
  let c = textureLoad(film_in, at, 0);
  let s = textureLoad(solid, at, 0).r;
  let h = max(c.r, 0.0);
  let wet = clamp(c.g / max(h, 0.0001), 0.0, 1.0);
  // How well the glass holds the film here. Vertical streaks make some columns easier to run in,
  // which is what splits an even sheet into separate drips; text and dry blood hold on harder.
  let p = vec2f(at);
  let streak = noise(vec2f(p.x * 0.11, p.y * 0.012)) * 0.7 + noise(p * vec2f(0.35, 0.05) + 40.0) * 0.3;
  let grip = (0.10 + 0.75 * streak * streak * streak) * (1.0 + 2.2 * s) + (1.0 - wet) * 1.2 - min(c.b, 1.0) * 0.06;
  return Cell(h, wet, c.b, max(grip, 0.05));
}

// Share of cell `a` that crosses to `b` in one substep, where `pull` is the force along that way.
// Dry glass ahead has to be wetted first, and that takes a thicker edge: it is what keeps a drip
// narrow with a round head instead of letting it spread like water.
fn outflow(a: Cell, b: Cell, pull: f32) -> f32 {
  let dry = 1.0 - smoothstep(0.02, 0.22, b.h);
  let free = max(a.h - a.grip * (1.0 + dry * 1.1) - dry * 0.42, 0.0);
  let mobility = free * a.h * (1.15 - P.force.w) * a.wet * P.clock.x;
  let fall = min(mobility * max(pull, 0.0) * 0.62, free * 0.2);
  // Levelling is capped well under the checkerboard limit of a four-way exchange.
  let level = max(a.h - b.h, 0.0);
  let even = min(mobility * level * 5.0 * (1.0 - dry * 0.4), level * 0.1);
  return min(fall + even, free * 0.24);
}

fn push(at: vec2f) -> vec2f {
  if (P.touch.x <= 0.0) { return vec2f(0.0); }
  let d = at - P.pointer.xy;
  let w = exp(-dot(d, d) / (P.touch.x * P.touch.x));
  return P.pointer.zw * w * 4.0;
}

@compute @workgroup_size(8, 8)
fn flow(@builtin(global_invocation_id) id: vec3u) {
  let at = vec2i(id.xy);
  let size = vec2i(P.size.xy);
  if (at.x >= size.x || at.y >= size.y) { return; }
  let me = cell(at);
  var h = me.h;
  var wet = me.h * me.wet;
  let pull_here = P.force.xy + push(vec2f(at));
  let ways = array<vec2i, 4>(vec2i(1, 0), vec2i(-1, 0), vec2i(0, 1), vec2i(0, -1));
  for (var k = 0; k < 4; k++) {
    let way = ways[k];
    let to = at + way;
    // The sides and the top are walls; what leaves the bottom row falls into the pool.
    if (to.x < 0 || to.x >= size.x || to.y < 0) { continue; }
    if (to.y >= size.y) {
      let gone = outflow(me, Cell(0.0, 1.0, 0.0, 0.0), P.force.y);
      h -= gone;
      wet -= gone * me.wet;
      continue;
    }
    let other = cell(to);
    let dir = vec2f(way);
    let gone = outflow(me, other, dot(pull_here, dir));
    let come = outflow(other, me, dot(P.force.xy + push(vec2f(to)), -dir));
    h += come - gone;
    wet += come * other.wet - gone * me.wet;
  }
  // Thin blood dries first and leaves its pigment behind; then the stain fades too.
  let dry = P.life.x * P.clock.x / (0.25 + h);
  wet = max(wet - h * dry, 0.0);
  let wetness = clamp(wet / max(h, 0.0001), 0.0, 1.0);
  let lost = h * min((1.0 - wetness) * P.clock.x * 0.35, 1.0);
  h = max(h - lost, 0.0);
  var stain = min(me.stain + lost * 0.8, 1.2) * (1.0 - min(P.life.y * P.clock.x, 1.0));
  if (P.touch.y >= 0.0) {
    // The squeegee: everything above its edge is gone, a bead of liquid rides just under it.
    let edge = P.touch.y + 5.0 * sin(f32(at.x) * 0.05 + P.clock.y * 3.0);
    let keep = smoothstep(edge - 2.0, edge + 2.0, f32(at.y));
    let bead = exp(-pow((f32(at.y) - edge - 5.0) / 4.0, 2.0)) * min(h + stain, 1.0) * 0.12;
    h = (h + bead) * keep;
    wet = (wet + bead) * keep;
    stain *= keep;
  }
  // Half floats drop changes smaller than their step, and a substep's often are: the film would
  // settle in terraces. Rounding at random keeps the average right.
  let coin = hash21(vec2f(at) + fract(P.clock.y * 7.13 + P.clock.z) * 311.0) - 0.5;
  let step = coin / 1024.0;
  h = max(h + h * step, 0.0);
  textureStore(film_out, at, vec4f(min(h, 12.0), min(max(wet + wet * step, 0.0), h), stain + stain * step, 0.0));
}

// ---- pool: shallow water along the bottom --------------------------------------------------------------

@group(1) @binding(5) var<storage, read> level_in: array<vec2f>;        // depth, velocity at the left face
@group(1) @binding(6) var<storage, read_write> level_out: array<vec2f>;

// Speed at the face between two columns after this substep. Depths then move with the new speeds:
// updating both from the old state makes every ripple grow until it is a saw blade.
fn face(left: f32, right: vec2f) -> f32 {
  let dt = P.clock.x;
  let u = right.y + (-420.0 * (right.x - left) + P.force.z) * dt;
  return clamp(u * (1.0 - min(1.3 * dt, 1.0)), -240.0, 240.0);
}

@compute @workgroup_size(64)
fn pool(@builtin(global_invocation_id) id: vec3u) {
  let n = i32(P.size.x);
  let i = i32(id.x);
  if (i >= n) { return; }
  let me = level_in[i];
  let left = level_in[max(i - 1, 0)];
  let right = level_in[min(i + 1, n - 1)];
  let dt = P.clock.x;
  let u = select(face(left.x, me), 0.0, i == 0);
  let v = select(face(me.x, right), 0.0, i == n - 1);
  // Donor-cell flux keeps the depth positive and the volume exact.
  let into = u * select(me.x, left.x, u > 0.0);
  let out = v * select(right.x, me.x, v > 0.0);
  var depth = max(me.x + (into - out) * dt, 0.0);
  let row = vec2i(i, i32(P.size.y) - 1);
  let above = cell(row);
  depth += outflow(above, Cell(0.0, 1.0, 0.0, 0.0), P.force.y) * 2.4;
  depth -= depth * min(P.life.z * dt * (1.0 + max(depth - P.life.w, 0.0)), 0.5);
  // A little surface tension, or the finest ripples never settle.
  depth += (left.x + right.x - 2.0 * me.x) * 0.12;
  level_out[i] = vec2f(max(depth, 0.0) * P.tone.z, u);
}

// ---- shade ----------------------------------------------------------------------------------------------

@group(1) @binding(7) var film_tex: texture_2d<f32>;
@group(1) @binding(8) var air_tex: texture_2d<f32>;
@group(1) @binding(9) var solid_tex: texture_2d<f32>;
@group(1) @binding(10) var smooth_samp: sampler;
@group(1) @binding(11) var<storage, read> levels: array<vec2f>;

struct Full { @builtin(position) pos: vec4f, @location(0) uv: vec2f }

@vertex
fn full_vs(@builtin(vertex_index) v: u32) -> Full {
  let p = vec2f(f32((v << 1u) & 2u), f32(v & 2u));
  return Full(vec4f(p.x * 2.0 - 1.0, 1.0 - p.y * 2.0, 0.0, 1.0), p);
}

// Cubic B-spline in four taps: the film is coarser than the screen, and its lighting needs a
// height with continuous slopes.
fn film_at(p: vec2f) -> vec4f {
  let q = p - 0.5;
  let i = floor(q);
  let f = q - i;
  let w0 = (1.0 - f) * (1.0 - f) * (1.0 - f) / 6.0;
  let w1 = (4.0 - 6.0 * f * f + 3.0 * f * f * f) / 6.0;
  let w3 = f * f * f / 6.0;
  let w2 = 1.0 - w0 - w1 - w3;
  let g0 = w0 + w1;
  let g1 = w2 + w3;
  let a = (i - 0.5 + w1 / g0) / P.size.xy;
  let b = (i + 1.5 + w3 / g1) / P.size.xy;
  return (textureSampleLevel(film_tex, smooth_samp, vec2f(a.x, a.y), 0.0) * g0.x
        + textureSampleLevel(film_tex, smooth_samp, vec2f(b.x, a.y), 0.0) * g1.x) * g0.y
       + (textureSampleLevel(film_tex, smooth_samp, vec2f(a.x, b.y), 0.0) * g0.x
        + textureSampleLevel(film_tex, smooth_samp, vec2f(b.x, b.y), 0.0) * g1.x) * g1.y;
}

fn depth_at(x: f32) -> f32 {
  let n = i32(P.size.x) - 1;
  let q = clamp(x - 0.5, 0.0, f32(n));
  let i = i32(q);
  return mix(levels[i].x, levels[min(i + 1, n)].x, fract(q));
}

struct Surface { h: f32, wet: f32, stain: f32, pool: f32, top: f32 }

fn surface(p: vec2f) -> Surface {
  let f = film_at(p);
  let air = textureSampleLevel(air_tex, smooth_samp, p / P.size.xy, 0.0).r;
  let below = p.y - (P.size.y - depth_at(p.x));
  let pool = smoothstep(-0.6, 3.2, below) * f32(P.tone.z > 0.5) * smoothstep(0.2, 1.4, depth_at(p.x));
  let h = max(f.r - 0.05, 0.0) + air + pool * 2.2;
  let wet = clamp((f.g + air + pool * 3.0) / max(f.r + air + pool * 3.0, 0.0001), 0.0, 1.0);
  // Surface tension rounds a wet edge up steeply: light the square root, not the raw thickness.
  let top = sqrt(h + 0.002) * 1.5 + h * 0.35;
  return Surface(h, wet, f.b, pool, top);
}

// Veins at the edges of the pane. Dividing the noise by its slope turns its zero line into a
// line of even width; `reach` thins it out towards the middle.
fn vein_line(field: f32, width: f32) -> f32 {
  let d = abs(field) / max(fwidth(field), 0.0001);
  return 1.0 - smoothstep(width * 0.35, width + 0.6, d);
}

fn veins(p: vec2f, reach: f32) -> f32 {
  let warp = vec2f(fbm(p * 0.02), fbm(p * 0.02 + 19.0)) * 60.0;
  let q = (p + warp) * 0.0135;
  let px = P.clock.w;
  let trunk = vein_line(noise(q) - 0.5, 1.5 * reach * px);
  let twig = vein_line(noise(q * 2.3 + 5.0) - 0.5, 0.75 * reach * px) * smoothstep(0.35, 0.8, reach);
  return max(trunk, twig * 0.6);
}

@fragment
fn shade_fs(in: Full) -> @location(0) vec4f {
  let p = in.uv * P.size.xy;
  let s = surface(p);
  let e = 0.75;
  let dx = surface(p + vec2f(e, 0.0)).top - surface(p - vec2f(e, 0.0)).top;
  let dy = surface(p + vec2f(0.0, e)).top - surface(p - vec2f(0.0, e)).top;
  let n = normalize(vec3f(-dx, -dy, 1.25));
  let light = P.tone.x;

  // Beer-Lambert: light goes in, bounces off the pane and comes back out, so a thin film is bright
  // arterial red and a thick one goes almost black.
  let deep = s.h * mix(1.0, 1.25, s.pool);
  let through = exp(-vec3f(1.05, 4.2, 3.9) * (deep + 0.16));
  let key = normalize(vec3f(-0.45, -0.75, 0.62));
  let facing = max(dot(n, key), 0.0);
  var body = vec3f(0.78, 0.20, 0.19) * through + vec3f(0.105, 0.003, 0.007);
  body *= 0.55 + 0.8 * facing;
  // The far side of a bead glows where the light it gathered leaves it.
  body += vec3f(0.30, 0.012, 0.014) * pow(max(dot(n.xy, -normalize(key.xy)), 0.0), 2.0) * exp(-deep * 0.5);
  // Dry blood: brown and flat, darkest at the rim where the pigment gathered.
  let rust = mix(vec3f(0.27, 0.035, 0.028), vec3f(0.36, 0.07, 0.05), light) * (0.8 + 0.4 * noise(p * 0.8));
  body = mix(rust, body, smoothstep(0.05, 0.6, s.wet));

  // Two highlights: a hard window and a soft sky, both only on wet blood.
  let half_way = normalize(key + vec3f(0.0, 0.0, 1.0));
  let gloss = pow(max(dot(n, half_way), 0.0), 240.0) * 1.1 + pow(max(dot(n, half_way), 0.0), 22.0) * 0.10;
  let fresnel = pow(1.0 - n.z, 3.0);
  let sky = smoothstep(0.1, 0.9, -n.y) * fresnel * 0.55;
  let shine = (gloss + sky) * smoothstep(0.15, 0.75, s.wet) * smoothstep(0.12, 0.6, s.h);

  var cover = 1.0 - exp(-deep * 3.6);
  cover = smoothstep(0.03, 0.55, cover) * 0.97;
  // Keep words readable under a thin film; thick drips and the pool still hide them.
  let ink = textureSampleLevel(solid_tex, smooth_samp, in.uv, 0.0).r;
  cover *= 1.0 - P.look.w * ink * (1.0 - smoothstep(0.8, 2.6, s.h)) * 0.55;

  var color = body + vec3f(1.0, 0.93, 0.9) * shine;
  var alpha = max(cover, min(shine, 1.0) * step(0.001, s.h));

  // Under the film: the stain, then the veins and the pulse at the edges.
  let stain = smoothstep(0.02, 0.55, s.stain) * mix(0.72, 0.5, light);
  color = mix(rust, color, alpha / max(alpha + stain * (1.0 - alpha), 0.0001));
  alpha = alpha + stain * (1.0 - alpha);
  let away = min(min(p.x, P.size.x - p.x), min(p.y, P.size.y - p.y));
  let edge = exp(-away / 46.0);
  let beat = P.look.y;
  let glow = edge * (0.04 + 0.20 * beat) + P.tone.y * (0.12 + 0.5 * edge);
  let reach = exp(-away / 70.0);
  let vein = veins(p, reach * (0.8 + 0.4 * beat)) * smoothstep(0.12, 0.7, reach) * (0.10 + 0.34 * beat);
  let under = clamp((glow + vein) * P.look.z, 0.0, 0.75);
  let pulse = mix(vec3f(0.62, 0.02, 0.04), vec3f(0.72, 0.10, 0.10), light);
  color = mix(pulse, color, alpha / max(alpha + under * (1.0 - alpha), 0.0001));
  alpha = (alpha + under * (1.0 - alpha)) * P.look.x;
  // Half a step of noise hides the 8-bit bands in the wide, faint glow.
  let grain = (hash21(in.pos.xy) - 0.5) / 255.0;
  return vec4f(clamp(color, vec3f(0.0), vec3f(1.0)), clamp(alpha + grain * step(0.004, alpha), 0.0, 1.0));
}
