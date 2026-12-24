// Draws the winter pictures of Oxed Screen VFX (Media/Textures/VFX/Winter).
//   node scripts/gen-winter-textures.js [mock.png] [part,part...]
// A small ray marcher: the snowman is modelled once, lit by one low sun and
// the sky, and every part of him is written as a picture of its own, shaded as
// it is in the whole, so that the parts put back together are the whole.
// PARTS says where each belongs; Winter.lua holds the same numbers. With a
// path, also writes a mock of the finished scene, to look at.
// What he wears for each class is modelled in winter-outfits.js: mage_hat,
// mage_tool and so on, and a scarf in two pictures, dye and trim, which the
// game colours for the class. DRAFT=1 draws quickly and roughly.
const fs = require('fs'), zlib = require('zlib'), path = require('path');
const { Worker, isMainThread, workerData, parentPort } = require('worker_threads');
const OUT = path.join(__dirname, '..', 'Media', 'Textures', 'VFX', 'Winter');

const { min, max, abs, sqrt, sin, cos, floor, PI, hypot, exp, pow, atan2 } = Math;
const clamp = (v, a = 0, b = 1) => max(a, min(b, v));
const smooth = (a, b, v) => { const t = clamp((v - a) / (b - a)); return t * t * (3 - 2 * t); };
const mix = (a, b, t) => a + (b - a) * t;
const mix3 = (a, b, t) => [mix(a[0], b[0], t), mix(a[1], b[1], t), mix(a[2], b[2], t)];

// ── Noise ───────────────────────────────────────────────────────────────────
const h3 = (x, y, z) => {
  let n = Math.imul(x, 374761393) ^ Math.imul(y, 668265263) ^ Math.imul(z, 1274126177);
  n = Math.imul(n ^ (n >>> 13), 1103515245); n = Math.imul(n ^ (n >>> 15), 852019);
  return ((n ^ (n >>> 16)) >>> 0) / 4294967296;
};
const n3 = (x, y, z) => {
  const i = floor(x), j = floor(y), k = floor(z), f = x - i, g = y - j, h = z - k;
  const e = t => t * t * t * (t * (t * 6 - 15) + 10), a = e(f), b = e(g), c = e(h);
  const l = (q, w) => mix(h3(i, q, w), h3(i + 1, q, w), a);
  return mix(mix(l(j, k), l(j + 1, k), b), mix(l(j, k + 1), l(j + 1, k + 1), b), c) - 0.5;
};
const at = (p, f, o = 0) => n3(p[0] * f + o, p[1] * f + o * 1.7, p[2] * f - o);

// ── The model ───────────────────────────────────────────────────────────────
// One unit is about 60 cm; the ground is y = 0, he looks along +z.
const LOW = [0, 0.6, 0], MID = [0.03, 1.5, 0.02], TOP = [0.0, 2.215, 0.05];
const R_LOW = 0.74, R_MID = 0.525, R_TOP = 0.365;
const ball = (p, c, r, sx = 1, sy = 1) => { const x = (p[0] - c[0]) / sx, y = (p[1] - c[1]) / sy, z = p[2] - c[2]; return (sqrt(x * x + y * y + z * z) - r) * 0.94; };
const seg = (p, a, b, r0, r1) => {
  const bx = b[0] - a[0], by = b[1] - a[1], bz = b[2] - a[2], px = p[0] - a[0], py = p[1] - a[1], pz = p[2] - a[2];
  const t = clamp((px * bx + py * by + pz * bz) / (bx * bx + by * by + bz * bz));
  return hypot(px - bx * t, py - by * t, pz - bz * t) - mix(r0, r1, t);
};
const smin = (a, b, k) => { const h = clamp(0.5 + 0.5 * (b - a) / k); return mix(b, a, h) - k * h * (1 - h); };
// Packed by hand: big soft dents, smaller lumps.
// Two noises turned against each other, so their grids never show.
const turned = p => [p[0] * 0.8 - p[1] * 0.6, p[0] * 0.48 + p[1] * 0.64 - p[2] * 0.6, p[0] * 0.36 + p[1] * 0.48 + p[2] * 0.8];
const lumps = (p, o) => { const q = turned(p); return (at(p, 2.3, o) + at(q, 3.1, o + 9)) * 0.034 + (at(p, 6.1, o + 3) + at(q, 7.9, o + 5)) * 0.019; };
const grain = p => at(turned(p), 15, 7) * 0.021 + at(p, 38, 11) * 0.0095 + at(p, 85, 5) * 0.0042;

// A point on a ball's front at x, y from its middle.
const front = (c, r, x, y, out = 0) => { const z = sqrt(max(0, r * r - x * x - y * y)), k = (r + out) / r; return [c[0] + x * k, c[1] + y * k, c[2] + z * k]; };
const COAL = (p, c, r, o) => (hypot(p[0] - c[0], (p[1] - c[1]) * 1.08, p[2] - c[2]) - r + max(abs(at(p, 26, o)) * 0.045, 0) - 0.006) * 0.75;
const EYES = [front(TOP, R_TOP, -0.122, 0.105, -0.004), front(TOP, R_TOP, 0.125, 0.1, -0.004)];
const MOUTH = [-1.02, -0.66, -0.28, 0.12, 0.5, 0.86].map((t, i) => front(TOP, R_TOP, sin(t) * 0.175, 0.035 - cos(t) * 0.165 + (i % 2) * 0.007, 0));
const BUTTONS = [front(MID, R_MID, 0.07, 0.2, 0.002), front(MID, R_MID, 0.085, 0.0, 0.004), front(MID, R_MID, 0.07, -0.21, 0.002)];
const NOSE = front(TOP, R_TOP, 0.004, 0.022, -0.06), TIP = [NOSE[0] + 0.21, NOSE[1] - 0.015, NOSE[2] + 0.44];
const carrot = p => {
  const b = [TIP[0] - NOSE[0], TIP[1] - NOSE[1], TIP[2] - NOSE[2]], l2 = b[0] ** 2 + b[1] ** 2 + b[2] ** 2;
  const t = clamp(((p[0] - NOSE[0]) * b[0] + (p[1] - NOSE[1]) * b[1] + (p[2] - NOSE[2]) * b[2]) / l2);
  const bend = 0.03 * sin(t * PI), ring = at([t * 1, 0, 0], 26, 2) * 0.012;
  return (hypot(p[0] - NOSE[0] - b[0] * t, p[1] - NOSE[1] - b[1] * t - bend, p[2] - NOSE[2] - b[2] * t) - 0.066 * pow(1 - t, 0.75) - 0.008 + ring) * 0.8;
};

// The hat, tilted a little; q is in its own space, y up from the brim.
const HAT = [0.015, 2.47, 0.03], TILT = -0.13, NOD = -0.07;
const hatSpace = p => {
  let x = p[0] - HAT[0], y = p[1] - HAT[1], z = p[2] - HAT[2];
  [x, y] = [x * cos(TILT) - y * sin(TILT), x * sin(TILT) + y * cos(TILT)];
  [y, z] = [y * cos(NOD) - z * sin(NOD), y * sin(NOD) + z * cos(NOD)];
  return [x, y, z];
};
const drum = (r, y, rad, y0, y1, round) => { const a = r - rad + round, b = max(y0 - y, y - y1) + round; return min(max(a, b), 0) + hypot(max(a, 0), max(b, 0)) - round; };
const hat = p => {
  const q = hatSpace(p), r = hypot(q[0], q[2]), a = atan2(q[2], q[0]);
  const wave = 0.018 * sin(a * 2 + 0.7) + 0.01 * sin(a * 3) + 0.05 * pow(clamp(r / 0.4), 3) * abs(cos(a));   // a worn brim, turned up at the sides
  const brim = drum(r, q[1] - wave, 0.395, -0.012, 0.014, 0.012);
  const h = clamp(q[1] / 0.44), crown = drum(r, q[1], 0.232 + 0.032 * (h - 0.4) ** 2 * 3 + 0.01 * sin(a * 3 + 2), 0, 0.44 - 0.03 * (1 - smooth(0, 0.18, r)) + 0.012 * sin(a + 1), 0.03);
  return (smin(brim, crown, 0.03) + at(q, 5, 4) * 0.014) * 0.8;
};
const HATSNOW = p => {   // what has settled on the brim and the top
  const q = hatSpace(p), r = hypot(q[0], q[2]), a = atan2(q[2], q[0]), n = at(q, 7, 21) * 0.05 + at(q, 18, 23) * 0.02;
  const top = hypot(r / 0.225, (q[1] - 0.432) / 0.05) - 1;
  const w = 0.018 * sin(a * 2 + 0.7) + 0.01 * sin(a * 3) + 0.05 * pow(clamp(r / 0.4), 3) * abs(cos(a));
  const rim = hypot((r - 0.31) / 0.075, (q[1] - w - 0.018) / 0.034) - 1;
  const patch = 0.5 * smooth(-0.1, 0.25, at([cos(a), sin(a), 0], 1.7, 31));
  return min(top * 0.045, rim * 0.03 + 0.03 * (0.5 - patch) * 1.2) + n * 0.45;
};

// The scarf: a ring round the neck and two ends down the chest.
const NECK = [0.012, 1.875, 0.04];
const ringAt = p => { const x = p[0] - NECK[0], z = p[2] - NECK[2], a = atan2(z, x), y = p[1] - NECK[1] - 0.025 * sin(a * 2 + 1) - 0.02 * x; return [a, hypot(x, z) - 0.31, y]; };
const TAILS = [{ x: -0.19, lean: 0.12, top: 1.9, foot: 1.13, w: 0.088, lift: 0.028 }, { x: -0.105, lean: -0.13, top: 1.9, foot: 1.36, w: 0.082, lift: 0.062 }];
const tailAt = (p, t) => {
  const d = t.top - p[1], cx = t.x - d * t.lean, x = p[0] - cx, y = p[1] - MID[1], qx = p[0] - MID[0];
  const s = sqrt(max(0.02, R_MID * R_MID - (y > 0 ? y * y : 0) - qx * qx));
  return [x, d, p[2] - MID[2] - s - t.lift - 0.012 * sin(d * 9 + t.x * 9) - 0.02 * (x / t.w) * sin(d * 5)];
};
const knit = (u, v) => { const c = u + abs(((v * 0.5) % 1 + 1) % 1 - 0.5) * 1.1; return abs(sin(c * PI)) * 0.6 + abs(sin(v * PI)) * 0.4; };   // rows of V stitches
const scarf = (p, rough = true) => {
  const [a, r, y] = ringAt(p);
  const fold = 0.014 * sin(y * 46 + sin(a * 3) * 1.6);
  let d = (hypot(r / 1.0, y / 0.98) - 0.086 - fold) * 0.72;
  if (rough) d -= (knit(a * 9, y * 26) - 0.5) * 0.009;
  for (const t of TAILS) {
    const [x, l, z] = tailAt(p, t);
    const end = p[1] - t.foot, strand = end < 0.075 ? abs(((x * 42) % 1 + 1) % 1 - 0.5) * 0.024 * smooth(0.075, 0.05, end) * 1.6 : 0;
    const ex = abs(x) - t.w + 0.02 * smooth(0.12, 0, l), ey = max(-end + at([x * 40, 0, 0], 1, 9) * 0.03, -l), ez = abs(z) - 0.017;
    let q = hypot(max(ex, 0), max(ey, 0), max(ez, 0)) + min(max(ex, ey, ez), 0) - 0.012 + strand;
    if (rough) q -= (knit(x * 30, l * 26) - 0.5) * 0.008;
    d = smin(d, q * 0.6, 0.02);
  }
  const knot = hypot(p[0] + 0.15, (p[1] - 1.845) * 1.05, p[2] - 0.40) - 0.085 - 0.012 * sin(p[0] * 60 + p[1] * 25);
  return smin(d, knot * 0.7, 0.025);
};

// An arm: a crooked branch with twigs for a hand. s: -1 his right, 1 his left.
const BRANCH = {
  '-1': [[[-0.36, 1.58, 0.03], [-0.72, 1.71, 0.08], 0.034, 0.029], [[-0.72, 1.71, 0.08], [-0.98, 1.93, 0.1], 0.028, 0.02], [[-0.98, 1.93, 0.1], [-1.07, 2.14, 0.12], 0.018, 0.007], [[-0.98, 1.93, 0.1], [-1.2, 2.02, 0.14], 0.016, 0.006], [[-0.9, 1.86, 0.09], [-0.92, 2.06, 0.02], 0.014, 0.006], [[-1.09, 1.975, 0.12], [-1.16, 1.93, 0.17], 0.009, 0.005], [[-0.64, 1.68, 0.07], [-0.67, 1.79, 0.12], 0.013, 0.006]],
  '1': [[[0.4, 1.6, 0.03], [0.76, 1.66, 0.1], 0.036, 0.029], [[0.76, 1.66, 0.1], [1.03, 1.86, 0.1], 0.029, 0.02], [[1.03, 1.86, 0.1], [1.24, 1.93, 0.13], 0.017, 0.006], [[1.03, 1.86, 0.1], [1.12, 2.08, 0.09], 0.017, 0.007], [[0.93, 1.785, 0.1], [0.93, 1.97, 0.16], 0.014, 0.006], [[1.08, 1.98, 0.095], [1.03, 2.07, 0.05], 0.009, 0.005], [[0.7, 1.65, 0.09], [0.78, 1.55, 0.14], 0.012, 0.006]],
};
const arm = (p, s) => { let d = 9; for (const [a, b, r0, r1] of BRANCH[s]) d = smin(d, seg(p, a, b, r0, r1), 0.014); return (d + at([p[0] * 0.5, p[1], p[2]], 40, 3) * 0.012 + at(p, 11, 8) * 0.016) * 0.8; };
const ARMSNOW = (p, s) => { let d = 9; for (const [a, b, r0, r1] of BRANCH[s].slice(0, 4)) d = min(d, seg(p, [a[0], a[1] + r0 * 0.75, a[2]], [b[0], b[1] + r1 * 0.8, b[2]], r0 * 0.8, r1 * 0.4)); return (d + 0.012 + at(p, 9, 14) * 0.05) * 0.8; };

// The heap of snow he stands in.
const heap = (x, z) => 0.2 * exp(-(x * x / 0.95 + z * z / 0.75)) + n3(x * 1.7 + 5, 0.5, z * 1.7) * 0.09 * exp(-(x * x + z * z) / 2) + n3(x * 6, 2.5, z * 6) * 0.018
  + 0.10 * exp(-(((hypot(x, z) - 0.58) / 0.17) ** 2)) * (0.8 + n3(x * 4 + 9, 6.5, z * 4) * 1.3);   // pushed up against his foot
const mound = p => (p[1] - heap(p[0], p[2])) * 0.75;

const low = p => ball(p, LOW, R_LOW, 1.03, 0.95) + lumps(p, 1);
const mid = p => ball(p, MID, R_MID, 1.02, 0.97) + lumps(p, 13);
const top = p => ball(p, TOP, R_TOP, 1, 1.02) + lumps(p, 27) * 0.75;
const pebbles = (p, list, r, o) => { let d = 9; for (let i = 0; i < list.length; i++) d = min(d, COAL(p, list[i], r, o + i * 5)); return d; };

// Each part's surfaces: [distance, stuff].
const SURF = {
  low: [[low, 'snow']],
  mid: [[mid, 'snow'], [p => pebbles(p, BUTTONS, 0.047, 40), 'coal']],
  head: [[top, 'snow'], [p => pebbles(p, EYES, 0.05, 60), 'coal'], [p => pebbles(p, MOUTH, 0.025, 80), 'coal'], [carrot, 'carrot']],
  scarf: [[scarf, 'wool']],
  hat: [[hat, 'felt'], [HATSNOW, 'snow']],
  armr: [[p => arm(p, -1), 'bark'], [p => ARMSNOW(p, -1), 'snow']],
  arml: [[p => arm(p, 1), 'bark'], [p => ARMSNOW(p, 1), 'snow']],
  mound: [[mound, 'snow']],
};
// The same scene, smooth and cheap: what throws shadows and hides the sky.
const plain = p => {
  let d = min(ball(p, LOW, R_LOW, 1.03, 0.95), ball(p, MID, R_MID, 1.02, 0.97), ball(p, TOP, R_TOP));
  d = min(d, p[1] - 0.2 * exp(-(p[0] * p[0] / 0.95 + p[2] * p[2] / 0.75)));
  if (p[1] > 2.2) { const q = hatSpace(p), r = hypot(q[0], q[2]); d = min(d, drum(r, q[1], 0.39, -0.012, 0.02, 0.01), drum(r, q[1], 0.235, 0, 0.43, 0.03)); }
  if (p[1] > 1.0 && p[1] < 2.2) {
    const [, r, y] = ringAt(p); d = min(d, hypot(r, y) - 0.095);
    const t = TAILS[0], [x, l, z] = tailAt(p, t); d = min(d, max(abs(x) - t.w, abs(z) - 0.03, t.foot - p[1], -l) * 0.7);
    d = min(d, seg(p, NOSE, TIP, 0.06, 0.01));
    for (const s of [-1, 1]) for (let i = 0; i < 2; i++) { const b = BRANCH[s][i]; d = min(d, seg(p, b[0], b[1], b[2], b[3])); }
  } else if (p[1] >= 2.2 && p[1] < 2.4) d = min(d, seg(p, NOSE, TIP, 0.06, 0.01));
  return d;
};

// The balls alone, for while he is being built: nothing on them yet to throw a
// shadow.
const BARE = {
  low0: p => min(ball(p, LOW, R_LOW, 1.03, 0.95), p[1] + 0.12),
  mid0: p => min(ball(p, LOW, R_LOW, 1.03, 0.95), ball(p, MID, R_MID, 1.02, 0.97)),
  head0: p => { let d = min(ball(p, MID, R_MID, 1.02, 0.97), ball(p, TOP, R_TOP)); if (p[1] > 1.9) d = min(d, seg(p, NOSE, TIP, 0.06, 0.01)); return d; },
};
for (const k in BARE) SURF[k] = SURF[k.slice(0, -1)];

// ── Light ───────────────────────────────────────────────────────────────────
const norm = v => { const l = hypot(...v) || 1; return [v[0] / l, v[1] / l, v[2] / l]; };
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const SUN = norm([-0.66, 0.62, 0.52]), SUNLIGHT = [1.22, 1.07, 0.86];
const PITCH = 0.12, UP = [0, cos(PITCH), -sin(PITCH)], VIEW = [0, -sin(PITCH), -cos(PITCH)], EYE = [0, sin(PITCH), cos(PITCH)];
const sky = d => { const t = smooth(-0.1, 0.9, d[1]); return [mix(0.70, 0.33, t), mix(0.78, 0.50, t), mix(0.92, 0.88, t)]; };
const shadow = (p, scene) => {
  let r = 1, t = 0.035;
  for (let i = 0; i < 40 && t < 3; i++) { const d = scene([p[0] + SUN[0] * t, p[1] + SUN[1] * t, p[2] + SUN[2] * t]); if (d < 0.0012) return 0; r = min(r, 9 * d / t); t += clamp(d, 0.02, 0.2); }
  return smooth(0, 1, r);
};
// Light from the sky and off the snow around, by a few rays over the surface.
const around = (p, n, seed, scene) => {
  const s = [0, 0, 0], N = 12;
  for (let i = 0; i < N; i++) {
    const z = 2 * ((i + h3(seed, i, 1)) / N) - 1, a = 2 * PI * h3(seed, i, 2), q = sqrt(1 - z * z);
    const d = norm([n[0] + q * cos(a) * 0.98, n[1] + z * 0.98, n[2] + q * sin(a) * 0.98]);
    let t = 0.04, hit = false;
    for (let k = 0; k < 14 && t < 1.6; k++) { const e = scene([p[0] + d[0] * t, p[1] + d[1] * t, p[2] + d[2] * t]); if (e < 0.004) { hit = true; break; } t += max(e, 0.03); }
    const c = hit ? (d[1] < -0.15 ? [0.56, 0.60, 0.68] : [0.36, 0.42, 0.53]) : d[1] < -0.02 ? [0.62, 0.66, 0.73] : sky(d);
    const w = hit ? 0.55 + 0.45 * clamp(t / 0.8) : 1;
    s[0] += c[0] * w; s[1] += c[1] * w; s[2] += c[2] * w;
  }
  return [s[0] / N, s[1] / N, s[2] / N];
};
const normal = (f, p, e) => norm([f([p[0] + e, p[1], p[2]]) - f([p[0] - e, p[1], p[2]]), f([p[0], p[1] + e, p[2]]) - f([p[0], p[1] - e, p[2]]), f([p[0], p[1], p[2] + e]) - f([p[0], p[1], p[2] - e])]);

function shade(p, f, stuff, seed, scene, dirt = 1) {
  const own = typeof stuff === 'object' ? stuff : null;   // see winter-outfits.js
  const bump = own ? (own.bump ? q => f(q) + own.bump(q) : f) : stuff === 'snow' ? q => f(q) + grain(q) : stuff === 'bark' ? q => f(q) + at([q[0] * 0.35, q[1], q[2]], 70, 5) * 0.008 : stuff === 'felt' ? q => f(q) + at(q, 60, 5) * 0.004 : f;
  const n = normal(bump, p, stuff === 'snow' ? 0.0045 : 0.003), big = normal(f, p, 0.02);
  let base, spec = 0, tight = 20, soft = 0;
  if (own) {
    base = own.c(p); spec = own.spec; tight = own.tight; soft = own.soft || 0;
    const dust = smooth(0.12, 0.36, at(p, 22, 61) + at(p, 70, 63) * 0.55 + clamp(big[1]) * 0.17) * smooth(0.1, 0.6, big[1]) * own.dust;
    base = mix3(base, [0.85, 0.89, 0.95], dust); if (dust > 0.3) spec *= 0.3;
  } else if (stuff === 'snow') {
    base = [0.93, 0.95, 0.975]; soft = 0.22;
    const patch = at(p, 4, 50); base = base.map(c => c * (1 + patch * 0.05));
    // Crumbs of earth and dry grass, rolled up with the snow.
    const F = 9, i = floor(p[0] * F), j = floor(p[1] * F), k = floor(p[2] * F);
    if (h3(i, j, k + 900) < 0.16 * dirt) {
      const c = [(i + 0.3 + 0.4 * h3(i, j, k + 1)) / F, (j + 0.3 + 0.4 * h3(i, j, k + 2)) / F, 0], t = h3(i, j, k + 3) * PI, l = 0.004 + 0.022 * pow(h3(i, j, k + 4), 3);
      const x = p[0] - c[0], y = p[1] - c[1], u = x * cos(t) + y * sin(t), v = -x * sin(t) + y * cos(t);
      base = mix3(base, [0.27, 0.2, 0.12], 0.8 * smooth(1.25, 0.7, hypot(u / l, v / 0.0042)));
    }
  } else if (stuff === 'coal') { base = [0.028, 0.028, 0.032]; spec = 0.5; tight = 26; }
  else if (stuff === 'carrot') {
    const t = clamp((p[2] - NOSE[2]) / 0.44), ring = at([t, 0, 0], 26, 2), fine = at([p[0] * 0.2, p[1] * 0.2, p[2]], 60, 4);
    base = mix3([0.62, 0.125, 0.008], [0.74, 0.21, 0.018], t).map(c => c * (1 + ring * 0.7 + fine * 0.35)); spec = 0.12; tight = 18; soft = 0.12;
  } else if (stuff === 'wool' || stuff === 'dye') {
    const [a, , y] = ringAt(p); let u = a * 1.9 + 0.35, st = knit(a * 9, y * 26);
    const t = TAILS.find((q, i) => { const [x, l, z] = tailAt(p, q); return p[1] < 1.80 && abs(x) < q.w + 0.03 && abs(z) < 0.05 && (i === 1 || p[1] < 1.36 || x < -0.02 || true); });
    if (t) { const [x, l] = tailAt(p, t); u = l * 5.2 + (t.x < -0.15 ? 0.1 : 0.45); st = knit(x * 30, l * 26); }
    const cream = smooth(0.70, 0.73, u - floor(u)) * smooth(0.97, 0.94, u - floor(u));
    base = mix3(stuff === 'dye' ? [0.66, 0.66, 0.66] : [0.42, 0.018, 0.026], stuff === 'dye' ? [0.80, 0.79, 0.77] : [0.80, 0.74, 0.62], cream).map(c => c * (0.62 + 0.6 * st) * (1 + at(p, 90, 6) * 0.35)); soft = 0.1;
    const flakes = smooth(0.16, 0.30, at(p, 13, 71) + at(p, 45, 73) * 0.5) * smooth(0.35, 0.8, big[1]);
    base = mix3(base, [0.93, 0.95, 0.98], flakes * 0.9);
    shade.trim = max(cream, flakes);
  } else if (stuff === 'felt') {
    const q = hatSpace(p), r = hypot(q[0], q[2]), band = q[1] > 0.028 && q[1] < 0.115 && r < 0.27;
    base = band ? [0.36, 0.03, 0.035].map(c => c * (0.85 + 0.3 * abs(sin(q[1] * 190)))) : [0.034, 0.031, 0.034].map(c => c * (1 + at(p, 45, 9) * 0.8 + at(p, 6, 19) * 0.7));
    spec = band ? 0.1 : 0.05; tight = band ? 14 : 5;
    const dust = smooth(0.12, 0.34, at(p, 22, 61) + at(p, 70, 63) * 0.55 + clamp(big[1]) * 0.13);
    base = mix3(base, [0.85, 0.89, 0.95], dust * 0.75);
  } else {   // bark
    const g = at([p[0] * 0.3, p[1], p[2]], 55, 6); base = mix3([0.13, 0.085, 0.055], [0.30, 0.215, 0.15], clamp(0.5 + g * 1.5 + at(p, 9, 12) * 0.8));
  }
  // Out of the plain scene first: it has none of the lumps.
  const o = p.slice(); for (let i = 0; i < 4; i++) { const d = scene(o); if (d > 0.012) break; for (let k = 0; k < 3; k++) o[k] += big[k] * (0.014 - d); }
  const sh = dot(big, SUN) > -0.3 ? shadow(o, scene) : 0, ndl = dot(n, SUN), lit = clamp((ndl + soft) / (1 + soft)) * sh, amb = around(o, big, seed, scene);
  const relief = 0.72 + 0.28 * clamp(0.55 + dot(n, norm([big[0], big[1] + 0.35, big[2]])) * 0.5) + 0.45 * (dot(n, big) - 1);
  const c = [0, 1, 2].map(i => base[i] * (SUNLIGHT[i] * lit + amb[i] * relief * 0.72));
  if (own && own.metal) {   // the sky and the snow, mirrored
    const k = 2 * dot(VIEW, n), r = [VIEW[0] - n[0] * k, VIEW[1] - n[1] * k, VIEW[2] - n[2] * k], e = r[1] < 0 ? mix3([0.50, 0.54, 0.62], [0.16, 0.18, 0.23], smooth(0, -0.9, r[1])) : sky(r).map(v => v * 1.25);
    for (let i = 0; i < 3; i++) c[i] = c[i] * 0.7 + base[i] * e[i] * (0.35 + 0.65 * amb[1]) * 1.1;
  }
  if (own && own.glow) { const e = 0.55 + 0.45 * clamp(dot(n, EYE)); for (let i = 0; i < 3; i++) c[i] += own.glow[i] * e; }
  // Light that went into the snow and came out just past the shadow's edge.
  if (stuff === 'snow') { const g = clamp(1 - abs(ndl + 0.05) * 3) * sh * 0.05; c[0] += g * 0.7; c[1] += g * 0.85; c[2] += g; }
  const hv = norm([SUN[0] + EYE[0], SUN[1] + EYE[1], SUN[2] + EYE[2]]), s = spec * pow(clamp(dot(n, hv)), tight) * sh; c[0] += s; c[1] += s * 0.96; c[2] += s * 0.9;
  if (spec) { const e = 0.09 * pow(1 - clamp(dot(n, EYE)), 3); c[0] += e * 0.7; c[1] += e * 0.85; c[2] += e; }
  // Single crystals that catch the sun.
  if (stuff === 'snow') { const F = 120, g = h3(floor(p[0] * F), floor(p[1] * F), floor(p[2] * F)); if (g > 0.988) { const w = (g - 0.988) / 0.012 * (0.12 + 0.75 * lit); c[0] += w; c[1] += w; c[2] += w; } }
  return c;
}
// A photograph's curve, then the screen's.
const film = v => { const x = max(0, v) * 0.66; const y = x * (2.51 * x + 0.03) / (x * (2.43 * x + 0.59) + 0.14); return pow(clamp(y * 1.02), 1 / 2.2); };

// ── The parts ───────────────────────────────────────────────────────────────
// Middle of the picture (x, height over the ground) and half its side, in
// units; keep the numbers in Winter.lua the same.
const PARTS = {
  armr:  { x: -0.40, y: 1.59, half: 0.92, px: 256 },
  arml:  { x: 0.42,  y: 1.60, half: 0.92, px: 256 },
  low:   { x: 0,     y: 0.60, half: 0.86, px: 256, sunk: true },
  mid:   { x: 0.03,  y: 1.49, half: 0.64, px: 256 },
  head:  { x: 0.02,  y: 2.18, half: 0.48, px: 256 },
  scarf: { x: -0.05, y: 1.60, half: 0.62, px: 256, hidden: ['head'] },
  hat:   { x: 0.015, y: 2.645, half: 0.50, px: 256 },
  mound: { x: 0,     y: 0.10, half: 1.70, px: 512, tall: 0.25, hidden: ['low'], fade: true },
};
const OUTFITS = require('./winter-outfits.js')({ at, smin, seg, drum, hatSpace, smooth, clamp, mix3, TOP });
for (const cls in OUTFITS) for (const kind in OUTFITS[cls]) {
  const o = OUTFITS[cls][kind], all = p => { let d = 9; for (const s of o.surf) d = min(d, s[0](p)); return d; };
  const body = kind === 'hat' ? p => min(ball(p, TOP, R_TOP, 1, 1.02), ball(p, MID, R_MID, 1.02, 0.97), seg(p, NOSE, TIP, 0.06, 0.01))
    : p => min(ball(p, LOW, R_LOW, 1.03, 0.95), ball(p, MID, R_MID, 1.02, 0.97), p[1] - 0.2 * exp(-(p[0] * p[0] / 0.95 + p[2] * p[2] / 0.75)));
  SURF[cls + '_' + kind] = o.surf;
  PARTS[cls + '_' + kind] = { ...o, surf: null, hidden: o.over, scene: p => min(all(p), body(p)), onto: kind === 'hat' && { all, body } };
}
SURF.dye = SURF.trim = [[scarf, 'dye']];
PARTS.dye = PARTS.scarf; PARTS.trim = { ...PARTS.scarf, trim: true };
for (const k in BARE) PARTS[k] = { ...PARTS[k.slice(0, -1)], sunk: false, scene: BARE[k] };
const project = (x, y) => [x, y * UP[1], y * UP[2]];   // a point of the plane facing the eye
const march = (o, list, far = 8) => {
  let t = 0;
  for (let i = 0; i < 150 && t < far; i++) {
    const p = [o[0] + VIEW[0] * t, o[1] + VIEW[1] * t, o[2] + VIEW[2] * t];
    let d = 9, w = null; for (const s of list) { const e = s[0](p); if (e < d) { d = e; w = s; } }
    if (d < 0.0012) return { t, p, s: w }; t += max(d * 0.85, 0.0012);
  }
  return null;
};

function render(name) {
  const P = PARTS[name], W = P.px, H = W * (P.tall || 1), S = process.env.DRAFT ? 1 : 3, im = { w: W, h: H, px: Buffer.alloc(W * H * 4) }, hy = P.half * (P.tall || 1);
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
    const c = [0, 0, 0]; let a = 0;
    for (let j = 0; j < S; j++) for (let i = 0; i < S; i++) {
      const u = P.x + ((x + (i + 0.5) / S) / W * 2 - 1) * P.half, v = P.y + (1 - (y + (j + 0.5) / S) / H * 2) * hy, o = project(u, v);
      o[0] -= VIEW[0] * 3; o[1] -= VIEW[1] * 3; o[2] -= VIEW[2] * 3;
      let hit = march(o, SURF[name]);
      if (P.onto) {   // he wears it: his face may be in front, and it throws its shadow on him
        const face = march(o, SURF.head);
        if (face && (!hit || face.t < hit.t)) {
          hit = null; const n = normal(top, face.p, 0.02), q = [0, 1, 2].map(i => face.p[i] + n[i] * 0.03);
          const s0 = shadow(q, P.onto.body), s1 = s0 > 0 ? shadow(q, P.onto.all) : 1, near = exp(-pow(max(0, P.onto.all(face.p)) / 0.045, 2));
          const k = clamp((1 - s1) * s0 * clamp(dot(n, SUN) * 2) * 0.5 + near * 0.32); if (k > 0.004) { c[0] += 0.10 * k; c[1] += 0.14 * k; c[2] += 0.25 * k; a += k; }
        }
      }
      if (!hit) {
        let lit = 0;
        for (const [m, r, col, str] of P.glow || []) { const h = (m[1] * UP[1] + m[2] * UP[2]), v0 = o[1] * UP[1] + o[2] * UP[2], k = str * exp(-((o[0] - m[0]) ** 2 + (v0 - h) ** 2) / (r * r) * 2.2), w = k * (1 - lit); lit += w; if (w > 0.004) { for (let z = 0; z < 3; z++) c[z] += col[z] * w; a += w; } }
        continue;
      }
      if (P.hidden) { let gone = false; for (const other of P.hidden) { const q = march(o, SURF[other]); if (q && q.t < hit.t) gone = true; } if (gone) continue; }
      if (P.sunk && hit.p[1] < heap(hit.p[0], hit.p[2]) - 0.05) continue;   // under the heap, whose edge is soft
      let k = 1;
      if (P.fade) { k = min(smooth(1, 0.55, hypot(hit.p[0] / 1.6, (hit.p[2] - 0.1) / 1.5)), smooth(1, 0.5, hypot(u / 1.62, (v - 0.1) / 0.4) + n3(u * 4, v * 9, 3) * 0.2)); if (k <= 0) continue; }
      const q = shade(hit.p, hit.s[0], hit.s[1], (y * W + x) * 9 + j * 3 + i, P.scene || plain);
      if (P.trim) { k *= shade.trim; if (k <= 0) continue; }
      c[0] += film(q[0]) * k; c[1] += film(q[1]) * k; c[2] += film(q[2]) * k; a += k;
    }
    const o = (y * W + x) * 4; if (a > 0) for (let i = 0; i < 3; i++) im.px[o + i] = clamp(c[i] / a) * 255; im.px[o + 3] = a / (S * S) * 255;
  }
  return im;
}

// A long low drift for the foot of the screen; its two ends meet.
function drift() {
  const W = 1024, H = 128, S = 2, im = { w: W, h: H, px: Buffer.alloc(W * H * 4) }, L = 12;
  const wave = (x, z, f, o) => { const q = 1 - smooth(0.75, 1, x / L); return mix(n3((x - L) * f + 60 + o, o, z * f), n3(x * f + 60 + o, o, z * f), q); };
  const tall = (x, z) => 0.62 + wave(x, z * 0.8, 0.42, 3) * 0.95 + wave(x, z, 1.15, 9) * 0.3 + wave(x, z, 3.7, 17) * 0.055 - 0.30 * z;
  const f = p => (p[1] - tall(p[0], p[2])) * 0.7;
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
    const c = [0, 0, 0]; let a = 0;
    for (let j = 0; j < S; j++) for (let i = 0; i < S; i++) {
      const o = project((x + (i + 0.5) / S) / W * L, (1 - (y + (j + 0.5) / S) / H) * 1.5 - 0.05);
      o[0] -= VIEW[0] * 5; o[1] -= VIEW[1] * 5; o[2] -= VIEW[2] * 5;
      const hit = march(o, [[f, 'snow']], 6.2); if (!hit) continue;
      const q = shade(hit.p, f, 'snow', (y * W + x) * 4 + j * 2 + i, f, 0.12);
      c[0] += film(q[0]); c[1] += film(q[1]); c[2] += film(q[2]); a++;
    }
    const o = (y * W + x) * 4; if (a > 0) for (let i = 0; i < 3; i++) im.px[o + i] = clamp(c[i] / a) * 255; im.px[o + 3] = a / (S * S) * 255;
  }
  return im;
}

// Falling snow: a clump of crystals a little out of focus, and single stars.
function flat(w, fn) {
  const im = { w, h: w, px: Buffer.alloc(w * w * 4) }, S = 4;
  for (let y = 0; y < w; y++) for (let x = 0; x < w; x++) {
    let a = 0, g = 0; for (let j = 0; j < S; j++) for (let i = 0; i < S; i++) { const r = fn((x + (i + 0.5) / S) / w * 2 - 1, 1 - (y + (j + 0.5) / S) / w * 2); const k = clamp(r[1]); a += k; g += clamp(r[0]) * k; }
    const o = (y * w + x) * 4; im.px[o] = im.px[o + 1] = im.px[o + 2] = a > 0 ? g / a * 255 : 255; im.px[o + 3] = a / (S * S) * 255;
  }
  return im;
}
const clump = seed => {
  const bits = []; for (let i = 0; i < 9; i++) bits.push([(h3(i, seed, 1) - 0.5) * 0.85, (h3(i, seed, 2) - 0.5) * 0.85, 0.14 + 0.2 * h3(i, seed, 3)]);
  return flat(64, (u, v) => { let a = 0; for (const [x, y, r] of bits) { const d = hypot(u - x, v - y) / r; a = 1 - (1 - a) * (1 - 0.72 * exp(-d * d * 0.9)); } return [0.9 + 0.1 * v, a * smooth(1, 0.72, hypot(u, v)) * (0.92 + 0.3 * n3(u * 7, v * 7, seed))]; });
};
const crystal = seed => flat(128, (u, v) => {
  const d = hypot(u, v), F = PI / 3, t = atan2(v, u) + 2 * PI, q = abs(((t + F / 2) % F) - F / 2), x = d * cos(q), y = d * sin(q);
  const line = (e, w) => smooth(w, w * 0.35, e); let a = x < 0.9 ? line(y, 0.04 * (1.15 - x * 0.6)) : 0;
  for (let k = 0; k < 5; k++) { const from = 0.2 + k * 0.145, len = (0.12 + 0.2 * h3(k, seed, 5)) * (k === 4 ? 0.55 : 1), l = (x - from) * cos(F) + y * sin(F), o = abs(-(x - from) * sin(F) + y * cos(F)); if (l > 0 && l < len) a = max(a, line(o, 0.03 * (1.1 - l / len * 0.6))); }
  const hex = x * 1 + y * 0.577; if (hex < 0.2) a = max(a, 0.42 + 0.4 * line(abs(hex - 0.18), 0.022) + 0.3 * line(abs(hex - 0.1), 0.02));
  return [0.86 + 0.14 * cos(t * 3 + 1), max(a, exp(-d * d * 7) * 0.22) * smooth(0.99, 0.9, d)];
});

const DRAW = { drift, flake1: () => clump(3), flake2: () => clump(8), crystal1: () => crystal(2), crystal2: () => crystal(11) };
for (const k in PARTS) DRAW[k] = () => render(k);

// Colour under the clear pixels too, or the edges get a dark line when scaled.
function bleed(im) {
  const { w, h, px } = im; let has = new Uint8Array(w * h); for (let i = 0; i < w * h; i++) has[i] = px[i * 4 + 3] > 0 ? 1 : 0;
  for (let pass = 0; pass < 8; pass++) {
    const next = has.slice();
    for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
      if (has[y * w + x]) continue; let n = 0; const s = [0, 0, 0];
      for (const [i, j] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) { const a = x + i, b = y + j; if (a < 0 || b < 0 || a >= w || b >= h || !has[b * w + a]) continue; n++; for (let k = 0; k < 3; k++) s[k] += px[(b * w + a) * 4 + k]; }
      if (n) { for (let k = 0; k < 3; k++) px[(y * w + x) * 4 + k] = s[k] / n; next[y * w + x] = 1; }
    }
    has = next;
  }
}
function tga(name, im) {
  const head = Buffer.alloc(18); head[2] = 2; head.writeUInt16LE(im.w, 12); head.writeUInt16LE(im.h, 14); head[16] = 32; head[17] = 0x28;
  const px = Buffer.from(im.px); for (let i = 0; i < px.length; i += 4) { px[i] = im.px[i + 2]; px[i + 2] = im.px[i]; }   // stored blue first
  fs.writeFileSync(path.join(OUT, name + '.tga'), Buffer.concat([head, px]));
}
const load = name => { const b = fs.readFileSync(path.join(OUT, name + '.tga')), w = b.readUInt16LE(12), h = b.readUInt16LE(14), px = Buffer.from(b.subarray(18)); for (let i = 0; i < px.length; i += 4) { const t = px[i]; px[i] = px[i + 2]; px[i + 2] = t; } return { w, h, px }; };

function save(file, C, W, H) {
  const raw = Buffer.alloc(H * (W * 3 + 1)); for (let y = 0; y < H; y++) for (let x = 0; x < W * 3; x++) raw[y * (W * 3 + 1) + 1 + x] = clamp(C[y * W * 3 + x]) * 255;
  const tb = [...Array(256)].map((_, n) => { for (let k = 0; k < 8; k++) n = n & 1 ? 0xedb88320 ^ (n >>> 1) : n >>> 1; return n >>> 0; });
  const crc = b => { let c = ~0; for (const x of b) c = tb[(c ^ x) & 255] ^ (c >>> 8); return ~c >>> 0; };
  const chunk = (t, q) => { const b = Buffer.concat([Buffer.from(t), q]), o = Buffer.alloc(8 + b.length); o.writeUInt32BE(q.length); b.copy(o, 4); o.writeUInt32BE(crc(b), 4 + b.length); return o; };
  const ih = Buffer.alloc(13); ih.writeUInt32BE(W); ih.writeUInt32BE(H, 4); ih[8] = 8; ih[9] = 2;
  fs.writeFileSync(file, Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ih), chunk('IDAT', zlib.deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]));
}

function mock(file) {
  const W = 1500, H = 900, C = new Float32Array(W * H * 3), U = 250, X0 = 430, Y0 = H - 70;
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) { const s = y / H, t = n3(x / 60, y / 90, 4) * 0.08; C.set([0.16 + s * 0.12 + t, 0.21 + s * 0.13 + t, 0.27 + s * 0.12 + t], (y * W + x) * 3); }
  const put = (im, cx, cy, w, h, al = 1) => {
    for (let y = max(0, floor(cy - h / 2)); y < min(H, cy + h / 2); y++) for (let x = max(0, floor(cx - w / 2)); x < min(W, cx + w / 2); x++) {
      const fx = clamp((x + 0.5 - cx + w / 2) / w * im.w - 0.5, 0, im.w - 1.001), fy = clamp((y + 0.5 - cy + h / 2) / h * im.h - 0.5, 0, im.h - 1.001), i = floor(fx), j = floor(fy), s = [0, 0, 0, 0];
      for (const [a, b, k] of [[0, 0, (1 - fx + i) * (1 - fy + j)], [1, 0, (fx - i) * (1 - fy + j)], [0, 1, (1 - fx + i) * (fy - j)], [1, 1, (fx - i) * (fy - j)]]) for (let q = 0; q < 4; q++) s[q] += im.px[((j + b) * im.w + i + a) * 4 + q] * k / 255;
      const o = (y * W + x) * 3, k = s[3] * al; for (let q = 0; q < 3; q++) C[o + q] = C[o + q] * (1 - k) + s[q] * k;
    }
  };
  const d = load('drift'); put(d, W / 2, H - 60, W, 130);
  const man = (x0, y0, u) => { for (const n of ['armr', 'arml', 'low', 'mid', 'head', 'scarf', 'hat', 'mound']) { const p = PARTS[n]; put(load(n), x0 + p.x * u, y0 - p.y * u, p.half * 2 * u, p.half * 2 * u * (p.tall || 1)); } };
  man(X0, Y0, U); man(1130, H - 45, 105);
  const fl = ['flake1', 'flake2', 'crystal1', 'crystal2'].map(load); fl.forEach((f, i) => put(f, 900 + i * 120, 150, 90, 90));
  for (let i = 0; i < 90; i++) { const f = fl[i % 6 === 0 ? 2 + i % 2 : i % 2], s = i % 6 === 0 ? 14 : 5 + 9 * h3(i, 1, 9); put(f, W * h3(i, 2, 9), H * h3(i, 3, 9), s, s, 0.45 + 0.45 * h3(i, 4, 9)); }
  save(file, C, W, H);
}

// Every outfit side by side: node scripts/gen-winter-textures.js sheet.png sheet
function sheet(file) {
  const U = 135, cw = 400, ch = 480, cols = 5, names = Object.keys(OUTFITS), W = cw * cols, H = ch * Math.ceil(names.length / cols), C = new Float32Array(W * H * 3).fill(0.36);
  const COLOUR = { warrior: 'C69B6D', paladin: 'F48CBA', hunter: 'AAD372', rogue: 'FFF468', priest: 'FFFFFF', deathknight: 'C41E3A', shaman: '0070DD', mage: '3FC7EB', warlock: '8788EE', monk: '00FF98', druid: 'FF7C0A', demonhunter: 'A330C9', evoker: '33937F' };
  const put = (im, cx, cy, w, h, t = [1, 1, 1]) => { for (let y = max(0, floor(cy - h / 2)); y < min(H, cy + h / 2); y++) for (let x = max(0, floor(cx - w / 2)); x < min(W, cx + w / 2); x++) {
    const i = floor(clamp((x + 0.5 - cx + w / 2) / w) * (im.w - 1)), j = floor(clamp((y + 0.5 - cy + h / 2) / h) * (im.h - 1)), q = (j * im.w + i) * 4, k = im.px[q + 3] / 255, o = (y * W + x) * 3; for (let z = 0; z < 3; z++) C[o + z] = C[o + z] * (1 - k) + im.px[q + z] / 255 * t[z] * k; } };
  names.forEach((n, i) => { const x0 = (i % cols + 0.55) * cw, y0 = (floor(i / cols) + 1) * ch - 40, c = COLOUR[n], t = [0, 2, 4].map(k => parseInt(c.slice(k, k + 2), 16) / 255);
    for (const [a, tint] of [[n + '_tool'], ['armr'], ['arml'], ['low'], ['mid'], ['head0'], ['dye', t], ['trim', n === 'priest' ? [1, 0.78, 0.36] : [1, 1, 1]], [n + '_hat'], ['mound']]) { const p = PARTS[a]; put(load(a), x0 + p.x * U, y0 - p.y * U, p.half * 2 * U, p.half * 2 * U * (p.tall || 1), tint); } });
  save(file, C, W, H);
}

if (isMainThread) {
  fs.mkdirSync(OUT, { recursive: true });
  if (process.argv[3] === 'sheet') { sheet(process.argv[2]); process.exit(); }
  const todo = process.argv[3] ? process.argv[3].split(',') : Object.keys(DRAW), started = Date.now();
  // The biggest pictures first, a few cores left free.
  todo.sort((a, b) => ['mound', 'drift', 'scarf', 'mid', 'low'].indexOf(b) - ['mound', 'drift', 'scarf', 'mid', 'low'].indexOf(a));
  let busy = 0;
  const next = () => {
    if (!todo.length) { if (!busy) { console.log('done in', ((Date.now() - started) / 1000).toFixed(0), 's'); if (process.argv[2]) mock(process.argv[2]); } return; }
    const name = todo.shift(), w = new Worker(__filename, { workerData: name }); busy++;
    w.on('error', e => { console.error(name, e); process.exitCode = 1; });
    w.on('exit', () => { busy--; next(); });
  };
  for (let i = 0; i < min(16, max(2, require('os').cpus().length - 6)); i++) next();
} else {
  const im = DRAW[workerData](); bleed(im); tga(workerData, im);
}
