// Draws the textures of Oxed Screen VFX's bigger effects (Media/Textures/VFX).
//   node scripts/gen-vfx-textures.js [mock.png]
// White or grey pictures with a soft alpha: the addon tints them. With a path,
// also writes a rough mock of the effects over a dark ground, to look at.
const fs = require('fs'), zlib = require('zlib'), path = require('path');
const OUT = path.join(__dirname, '..', 'Media', 'Textures', 'VFX');
const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v));
const smooth = (a, b, v) => { const t = clamp((v - a) / (b - a)); return t * t * (3 - 2 * t); };
const gauss = (d, s) => Math.exp(-(d * d) / (2 * s * s));
// Smooth repeatable noise in one dimension.
const hash = n => { const s = Math.sin(n * 127.1) * 43758.5453; return s - Math.floor(s); };
const noise = v => { const i = Math.floor(v), f = v - i, u = f * f * (3 - 2 * f); return hash(i) * (1 - u) + hash(i + 1) * u; };

// fn(u, v) -> [grey, alpha], u and v from -1 to 1, v up. Four samples a pixel way.
function draw(w, h, fn) {
  const px = Buffer.alloc(w * h * 4), N = 3;
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    let g = 0, a = 0;
    for (let j = 0; j < N; j++) for (let i = 0; i < N; i++) {
      const r = fn((x + (i + 0.5) / N) / w * 2 - 1, 1 - (y + (j + 0.5) / N) / h * 2);
      g += r[0] * clamp(r[1]); a += clamp(r[1]);
    }
    const o = (y * w + x) * 4, c = a > 0 ? clamp(g / a) * 255 : 255;
    px[o] = px[o + 1] = px[o + 2] = c; px[o + 3] = a / (N * N) * 255;
  }
  return { w, h, px };
}
function tga(name, im) {
  const head = Buffer.alloc(18); head[2] = 2; head.writeUInt16LE(im.w, 12); head.writeUInt16LE(im.h, 14); head[16] = 32; head[17] = 0x28;
  fs.writeFileSync(path.join(OUT, name + '.tga'), Buffer.concat([head, im.px]));   // grey, so BGR = RGB
}

const T = {};
// A shaft of light: bright at the foot, streaked, gone before the top.
T.beam = draw(128, 256, (u, v) => {
  const up = (v + 1) / 2;
  const spread = 0.2 + up * 0.14;
  const streaks = 0.62 + 0.38 * noise(u / (0.75 + up * 0.5) * 9 + 20);
  const a = (gauss(u, spread) * 0.75 * streaks + gauss(u, spread * 0.3) * 0.45) * (1 - smooth(0.25, 1, up)) * smooth(0, 0.1, up);
  return [1, a * smooth(1, 0.75, Math.abs(u))];
});
T.glow = draw(128, 128, (u, v) => { const d = Math.hypot(u, v); return [1, Math.pow(clamp(1 - d), 2.2)]; });
// A shock wave: a thin bright rim with a soft inside.
T.wave = draw(256, 256, (u, v) => {
  const d = Math.hypot(u, v);
  return [1, gauss(d - 0.86, 0.022) + (d < 0.86 ? Math.pow(d / 0.86, 7) * 0.4 : 0) + gauss(d - 0.72, 0.012) * 0.25];
});
// Rays from a middle, of uneven length and strength.
T.rays = draw(256, 256, (u, v) => {
  const d = Math.hypot(u, v), t = Math.atan2(v, u);
  let a = 0;
  for (let k = 0; k < 16; k++) {
    const at = (k + hash(k) * 0.6) * Math.PI / 8, len = 0.55 + 0.42 * hash(k + 40), wide = 0.05 + 0.06 * hash(k + 80);
    let q = Math.abs(((t - at) % (2 * Math.PI) + 3 * Math.PI) % (2 * Math.PI) - Math.PI);
    a += gauss(q, wide) * Math.pow(clamp(1 - d / len), 1.2) * (0.45 + 0.4 * hash(k + 7));
  }
  return [1, a * smooth(0, 0.12, d) + Math.pow(clamp(1 - d * 3), 2) * 0.6];
});
// A feather, tip up and to the right: a curved quill, two vanes, a few splits.
T.feather = draw(128, 128, (u, v) => {
  const c = Math.cos(-0.6), s = Math.sin(-0.6);
  let x = u * c - v * s, y = u * s + v * c;               // along y
  x -= 0.13 * (1 - y * y) - 0.05;
  const p = (y + 0.55) / 1.45;                              // 0 at the vane's foot, 1 at the tip
  const quill = Math.abs(x) < 0.014 + 0.012 * (1 - p) && y > -0.93 && y < 0.8 ? 1 : 0;
  let a = 0, g = 1;
  if (p > 0 && p < 1) {
    const side = x > 0 ? 1 : 0.78, width = 0.27 * side * Math.pow(Math.sin(Math.PI * Math.pow(p, 0.75)), 0.62);
    const barb = y * 1 - Math.abs(x) * 0.95;                // barbs run up and out
    const cut = noise(barb * 13 + (x > 0 ? 5 : 60)) > 0.8 ? smooth(0.35, 0.95, Math.abs(x) / width) : 0;
    a = smooth(width, width - 0.035, Math.abs(x)) * (1 - cut);
    g = 0.8 + 0.12 * Math.sin(barb * 95) + 0.12 * (x > 0 ? 1 : 0) - 0.12 * Math.abs(x) / width;
  }
  const down = p <= 0.1 && y > -0.68 ? gauss(x, 0.1) * gauss(y + 0.52, 0.09) * 0.5 : 0;
  if (quill) return [0.98, 1];
  return [g, Math.max(a * 0.96, down)];
});
// A splinter of crystal: four facets, a light edge.
const inside = (P, x, y) => { let r = true; for (let i = 0; i < P.length; i++) { const a = P[i], b = P[(i + 1) % P.length]; if ((b[0] - a[0]) * (y - a[1]) - (b[1] - a[1]) * (x - a[0]) > 0) r = false; } return r; };
T.shard = draw(64, 64, (u, v) => {
  const top = [0.12, 0.95], right = [0.34, 0.1], foot = [-0.1, -0.95], left = [-0.36, -0.15], mid = [0.02, 0.05];
  for (const [P, g] of [[[top, right, mid], 1], [[right, foot, mid], 0.55], [[foot, left, mid], 0.4], [[left, top, mid], 0.78]])
    if (inside(P, u, v)) return [g, 0.97];
  return [1, 0];
});
// A blade's stroke from the lower left to the upper right, thin at both ends.
T.slash = draw(256, 256, (u, v) => {
  const along = (u + v) / Math.SQRT2, off = (v - u) / Math.SQRT2 - 0.16 * (1 - along * along);
  const p = (along + 1.1) / 2.2, w = 0.085 * Math.pow(clamp(Math.sin(Math.PI * clamp(p))), 1.4) * (0.5 + p * 0.7);
  if (w < 0.002) return [1, 0];
  const core = off < 0 ? smooth(-w, 0, off) : smooth(w * 0.35, 0, off);
  return [1, core + gauss(off, w * 1.3) * 0.35 * smooth(0, 0.15, p) * smooth(1, 0.85, p)];
});
// A chevron, for a rank gained.
T.chevron = draw(128, 128, (u, v) => {
  const d = v - 0.38 + Math.abs(u) * 0.62, end = smooth(0.86, 0.8, Math.abs(u));
  const body = smooth(0.16, 0.13, Math.abs(d)) * end;
  return [0.72 + 0.28 * smooth(-0.13, 0.13, d), Math.max(body, gauss(d, 0.22) * 0.3 * smooth(1, 0.6, Math.abs(u)))];
});
// Behind a banner: a dark band fading to its ends, and the thin line along it.
T.band = draw(256, 64, (u, v) => [1, smooth(1, 0.25, Math.abs(u)) * smooth(1, 0.35, Math.abs(v))]);
T.line = draw(256, 16, (u, v) => [1, smooth(1, 0, Math.abs(u)) * gauss(v, 0.28)]);

// A spark in flight, head up: a bright point with a thin tail. Thin and inside
// the circle, so it can be turned any way.
T.streak = draw(64, 64, (u, v) => {
  const p = (v + 0.95) / 1.7, w = 0.02 + 0.06 * clamp(p);
  const tail = p > 0 && p < 1 ? gauss(u, w) * Math.pow(p, 0.9) : 0;
  return [1, tail + Math.pow(clamp(1 - Math.hypot(u, v - 0.7) / 0.2), 1.2)];
});
// A point of light: a solid heart in a soft halo, with a faint cross.
T.spark = draw(64, 64, (u, v) => {
  const d = Math.hypot(u, v), end = smooth(1, 0.6, d);
  return [1, (smooth(0.3, 0.16, d) + Math.pow(clamp(1 - d), 2.4) * 0.7 + (gauss(u, 0.035) + gauss(v, 0.035)) * Math.pow(clamp(1 - d), 1.5) * 0.6) * end];
});
// A puff of smoke.
const noise2 = (x, y) => {
  const i = Math.floor(x), j = Math.floor(y), f = x - i, g = y - j, a = f * f * (3 - 2 * f), b = g * g * (3 - 2 * g), h = (m, n) => hash(m + n * 57.3 + 11);
  return (h(i, j) * (1 - a) + h(i + 1, j) * a) * (1 - b) + (h(i, j + 1) * (1 - a) + h(i + 1, j + 1) * a) * b;
};
const cloud = (x, y) => noise2(x, y) * 0.55 + noise2(x * 2.1 + 9, y * 2.1) * 0.28 + noise2(x * 4.3, y * 4.3 + 5) * 0.17;
T.smoke = draw(128, 128, (u, v) => {
  const d = Math.hypot(u, v), n = cloud(u * 2.6 + 20, v * 2.6 + 30);
  return [0.75 + n * 0.4, smooth(1, 0.15, d + (n - 0.5) * 0.9) * (0.35 + n * 0.75) * smooth(1, 0.8, d)];
});
// The edges of the whole screen, clear in the middle.
T.edge = draw(128, 128, (u, v) => [1, Math.pow(smooth(0.5, 1.3, Math.hypot(u, v)), 1.3)]);
// Glass struck in the middle: jagged cracks, and pieces of rings between them.
T.crack = draw(256, 256, (u, v) => {
  const d = Math.hypot(u, v), t = Math.atan2(v, u), K = 13;
  let a = 0;
  for (let k = 0; k < K; k++) {
    const len = 0.5 + 0.45 * hash(k + 3), z = d * 6 + k * 31, i = Math.floor(z);
    const bend = (hash(i) + (hash(i + 1) - hash(i)) * (z - i) - 0.5) * 0.3;   // straight pieces, sharp turns
    const at = (k + hash(k + 90) * 0.7) * 2 * Math.PI / K + bend;
    const q = Math.abs(((t - at) % (2 * Math.PI) + 3 * Math.PI) % (2 * Math.PI) - Math.PI) * d;
    if (d < len) a = Math.max(a, smooth(0.017 * (1 - d / len) + 0.004, 0, q) + gauss(q, 0.03) * 0.22 * (1 - d / len));
  }
  for (const [r, seed] of [[0.24, 5], [0.45, 17], [0.66, 41]]) {
    const cell = Math.floor((t + Math.PI) / (2 * Math.PI) * K);
    if (hash(cell + seed) > 0.45) a = Math.max(a, smooth(0.011, 0, Math.abs(d * Math.cos(((t + Math.PI) / (2 * Math.PI) * K - cell - 0.5) * 0.48) - r - (hash(cell + seed * 2) - 0.5) * 0.12)) * 0.8);
  }
  return [1, a + Math.pow(clamp(1 - d * 5), 1.5)];
});
// One long rounded plume from its root; [shade, alpha] or null outside it.
const plume = (x, y, rx, ry, dir, len, wide) => {
  const c = Math.cos(dir), s = Math.sin(dir), l = ((x - rx) * c + (y - ry) * s) / len, o = (y - ry) * c - (x - rx) * s;
  if (l <= 0 || l >= 1) return null;
  const w = wide * Math.pow(Math.sin(Math.PI * Math.pow(l, 1.25) * 0.86 + 0.25), 0.55) * smooth(1, 0.9, l), k = Math.abs(o) / w;
  if (!(k < 1)) return null;
  const quill = smooth(0.1, 0.03, k) * (1 - l);
  return [0.98 - 0.42 * Math.pow(k, 3) - 0.16 * (o < 0 ? k : 0) - 0.12 * (1 - l) + 0.05 * Math.sin((l * len - Math.abs(o) * 0.8) * 130) + quill * 0.12, smooth(1, 0.9, k)];
};
// A pair of spread wings with room for a body between them.
const PLUMES = [];
{
  const bone = t => [0.24 + 1.12 * t, -0.12 + 0.78 * Math.sin(Math.PI * (0.06 + t * 0.55))];
  for (const [n, from, len, wide, a0, a1] of [[17, 0, 1, 0.075, -1.75, 0.12], [15, 0, 0.56, 0.066, -1.7, -0.1], [13, 0, 0.3, 0.06, -1.6, -0.2]])
    for (let i = 0; i < n; i++) {
      const t = i / (n - 1), b = bone(t);
      PLUMES.push([b[0], b[1], a0 + (a1 - a0) * Math.pow(t, 1.5), len * (0.55 + 0.4 * Math.sin(Math.PI * (0.12 + t * 0.62)) - (t > 0.8 ? (t - 0.8) * 0.9 : 0)), wide]);
    }
}
T.wings = draw(512, 256, (u, v) => {
  const x = Math.abs(u) * 2, y = v;
  for (let i = PLUMES.length - 1; i >= 0; i--) {
    const p = PLUMES[i], r = plume(x, y, ...p);
    if (r) return [r[0], r[1]];
  }
  return [1, 0];
});
// A wreath of laurel, open at the top.
const LEAVES = [];
for (let i = 0; i < 11; i++) {
  const t = -Math.PI / 2 + 0.16 + i * 0.232, x = Math.cos(t) * 0.7, y = Math.sin(t) * 0.7, size = 0.33 - i * 0.012;
  LEAVES.push([x, y, t + Math.PI / 2 - 0.62, size], [x, y, t + Math.PI / 2 + 0.55, size * 0.92]);
}
T.laurel = draw(256, 256, (u, v) => {
  const x = Math.abs(u), y = v;
  for (let i = LEAVES.length - 1; i >= 0; i--) {
    const [rx, ry, dir, len] = LEAVES[i], c = Math.cos(dir), s = Math.sin(dir), l = ((x - rx) * c + (y - ry) * s) / len, o = (y - ry) * c - (x - rx) * s;
    if (l <= 0 || l >= 1) continue;
    const w = len * 0.25 * Math.sin(Math.PI * Math.pow(l, 0.8)), k = Math.abs(o) / w;
    if (k < 1) return [(o > 0 ? 1 : 0.66) - 0.2 * k * k - (k < 0.1 ? 0.22 : 0), smooth(1, 0.88, k)];
  }
  const t = Math.atan2(y, x), d = Math.hypot(x, y);
  return [0.6, t < 1.0 ? smooth(0.018, 0.008, Math.abs(d - 0.7)) : 0];
});

// A round seal of light: two rims with signs between them, an eight-point star inside.
T.sigil = draw(256, 256, (u, v) => {
  const d = Math.hypot(u, v), t = Math.atan2(v, u) + Math.PI, K = 18, line = (q, w) => smooth(w, w * 0.35, Math.abs(q));
  let a = Math.max(line(d - 0.9, 0.02), line(d - 0.7, 0.013), line(d - 0.33, 0.013) * 0.8);
  for (const turn of [0, Math.PI / 4]) {
    const c = Math.cos(turn), s = Math.sin(turn), q = Math.max(Math.abs(u * c - v * s), Math.abs(u * s + v * c));
    a = Math.max(a, line(q - 0.492, 0.013) * 0.85);
  }
  // A sign is a stem and two strokes, picked from these.
  const z = t / (2 * Math.PI) * K, k = Math.floor(z), x = (0.5 - z + k) * 2 * Math.PI / K * 0.8, y = d - 0.8, w = 0.013;
  const stroke = (x1, y1, x2, y2) => {
    const l = clamp(((x - x1) * (x2 - x1) + (y - y1) * (y2 - y1)) / ((x2 - x1) ** 2 + (y2 - y1) ** 2));
    a = Math.max(a, line(Math.hypot(x - x1 - (x2 - x1) * l, y - y1 - (y2 - y1) * l), w));
  };
  const S = [[0, 0.055, 0.045, 0.02], [0, 0.02, 0.045, 0.055], [0, 0, 0.045, -0.04], [0, -0.055, 0.045, -0.02], [-0.045, 0.05, 0, 0.015], [-0.045, -0.05, 0, -0.01], [-0.045, 0, 0.045, 0]];
  const one = Math.floor(hash(k + 2) * 7), two = (one + 1 + Math.floor(hash(k + 33) * 6)) % 7;
  stroke(0, -0.06, 0, 0.06); stroke(...S[one]); stroke(...S[two]);
  return [1, (a + gauss(d - 0.9, 0.04) * 0.25 + gauss(d - 0.7, 0.04) * 0.15) * smooth(1, 0.94, d)];
});
// A keystone: a six-sided block with a bevelled rim round a rough face; and the
// same block in five pieces, each drawn where it belongs, so that together they
// are the whole. The seams between them glow in a picture of their own.
const CUTS = [0.35, 1.7, 2.75, 4.05, 5.35];
const cutAt = (k, d) => { const z = d * 5 + k * 17, i = Math.floor(z); return CUTS[k] + (hash(i) + (hash(i + 1) - hash(i)) * (z - i) - 0.5) * 0.55; };
const stone = (u, v) => {
  let d = -1, face = 0;
  for (let k = 0; k < 6; k++) { const t = k * Math.PI / 3, q = u * Math.cos(t) + v * Math.sin(t); if (q > d) { d = q; face = t; } }
  const lit = Math.cos(face - 2.2), a = smooth(0.815, 0.795, d), rough = cloud(u * 5 + 40, v * 5 + 13);
  if (d > 0.77) return [0.5 + lit * 0.12, a];
  if (d > 0.61) return [0.66 + lit * 0.26 + (rough - 0.5) * 0.16, a];
  if (d > 0.575) return [0.2 - lit * 0.1, a];
  return [0.36 + (rough - 0.5) * 0.42 + 0.12 * v - 0.08 * u + (d > 0.55 ? 0.1 : 0), a];
};
const pieceOf = (u, v) => {
  const d = Math.hypot(u, v), t = (Math.atan2(v, u) + 2 * Math.PI) % (2 * Math.PI);
  for (let k = 0; k < 5; k++) if (t >= cutAt(k, d) && (k === 4 || t < cutAt(k + 1, d))) return k;
  return 4;
};
T.stone = draw(256, 256, stone);
for (let k = 0; k < 5; k++) T['stone' + (k + 1)] = draw(256, 256, (u, v) => pieceOf(u, v) === k ? stone(u, v) : [1, 0]);
T.seams = draw(256, 256, (u, v) => {
  const d = Math.hypot(u, v), t = Math.atan2(v, u);
  let a = Math.pow(clamp(1 - d * 4), 1.5), h = -1;
  for (let k = 0; k < 6; k++) h = Math.max(h, u * Math.cos(k * Math.PI / 3) + v * Math.sin(k * Math.PI / 3));
  for (let k = 0; k < 5; k++) {
    const q = Math.abs(((t - cutAt(k, d)) % (2 * Math.PI) + 3 * Math.PI) % (2 * Math.PI) - Math.PI) * d;
    a = Math.max(a, smooth(0.022, 0.004, q) + gauss(q, 0.045) * 0.45);
  }
  return [1, a * smooth(0.86, 0.78, h)];
});
// A five-point star, cut like a gem.
T.star = draw(128, 128, (u, v) => {
  const t = Math.atan2(u, v) + 2 * Math.PI, F = 2 * Math.PI / 5, q = ((t + F / 2) % F) - F / 2, d = Math.hypot(u, v);
  const x = Math.abs(d * Math.sin(q)), y = d * Math.cos(q), R = 0.9, r = 0.4, ix = r * Math.sin(F / 2), iy = r * Math.cos(F / 2);
  const off = ((R - y) * ix - x * (R - iy)) / Math.hypot(ix, R - iy);          // how far inside the edge
  const dir = Math.atan2(u, v) - q + (q > 0 ? 1 : -1) * 0.9;                    // where this facet looks
  const rim = smooth(0.06, 0.045, off);
  return [clamp(0.72 + 0.26 * Math.cos(dir + 0.6) + rim * 0.16), smooth(0, 0.025, off)];
});

fs.mkdirSync(OUT, { recursive: true });
for (const k in T) tga(k, T[k]);
console.log(Object.keys(T).length, 'textures in', OUT);

if (process.argv[2]) {
  const W = 1500, H = 1240, C = new Float32Array(W * H * 3);
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) { const b = 0.2 + 0.05 * noise(x / 23 + 7 * Math.floor(y / 40)) - 0.06 * (y % 620) / 620; C.set([b * 1.05, b * 0.95, b * 0.9], (y * W + x) * 3); }
  const put = (t, cx, cy, w, h, col, al = 1, add = true, rot = 0) => {
    const im = T[t], c = Math.cos(rot), s = Math.sin(rot), R = Math.ceil(Math.hypot(w, h) / 2);
    for (let y = Math.max(0, cy - R | 0); y < Math.min(H, cy + R); y++) for (let x = Math.max(0, cx - R | 0); x < Math.min(W, cx + R); x++) {
      const dx = x - cx, dy = y - cy, a = (dx * c - dy * s) / w + 0.5, b = (dx * s + dy * c) / h + 0.5;
      if (a < 0 || b < 0 || a >= 1 || b >= 1) continue;
      const o = ((b * im.h | 0) * im.w + (a * im.w | 0)) * 4, k = im.px[o + 3] / 255 * al, g = im.px[o] / 255, i = (y * W + x) * 3;
      for (let q = 0; q < 3; q++) C[i + q] = add ? C[i + q] + g * col[q] * k : C[i + q] * (1 - k) + g * col[q] * k;
    }
  };
  const L = [1, .93, .65], G = [1, .85, .3], N = [.35, 1, .45], D = [1, .15, .12], r = (i, a, b) => a + (b - a) * hash(i);
  const pi = Math.PI, W1 = [1, 1, 1];
  // back to life
  put('rays', 190, 400, 460, 460, G, .3); put('beam', 190, 300, 330, 600, G, .55); put('beam', 190, 290, 150, 620, L, .6);
  put('wave', 190, 560, 330, 90, G, .8); put('wave', 190, 560, 210, 56, L, .6); put('glow', 190, 550, 300, 110, L, .7);
  put('wings', 190, 420, 370, 185, [1, .97, .9], .95, false); put('wings', 190, 420, 370, 185, G, .15); put('wave', 190, 330, 84, 24, G, 1);
  for (let i = 0; i < 8; i++) put('feather', 190 + r(i, -170, 170), r(i + 50, 150, 540), r(i + 9, 28, 44), r(i + 9, 28, 44), [1, .98, .92], .95, false, r(i + 70, -1.5, 1.5));
  // new rank
  const burst = (x, y, n, d, size, col) => { for (let i = 0; i < n; i++) { const t = (i + hash(i) * .5) * 2 * pi / n, q = d * (.7 + .3 * hash(i + 4)); put('streak', x + Math.cos(t) * q, y - Math.sin(t) * q, size, size, col, 1, true, t - pi / 2); } };
  put('rays', 560, 300, 480, 480, N, .55); put('rays', 560, 300, 400, 400, G, .35, true, .4); put('glow', 560, 300, 330, 330, N, .4);
  burst(560, 300, 22, 215, 60, N); put('laurel', 560, 300, 290, 290, G, 1, false);
  [0, 1, 2].forEach(i => put('chevron', 560, 350 - i * 44, 120 - i * 12, 120 - i * 12, i == 2 ? G : N, 1, false));
  // player kill
  put('smoke', 930, 300, 380, 380, [.45, .03, .03], .7, false); put('glow', 930, 300, 340, 340, D, .6); put('crack', 930, 300, 400, 400, [1, .6, .55], .9);
  for (const t of [0, pi / 2]) { put('slash', 930, 300, 380, 380, D, 1, true, t); put('slash', 930, 300, 340, 340, [1, .8, .7], 1, true, t); }
  burst(930, 300, 18, 180, 56, [1, .35, .2]);
  for (let i = 0; i < 18; i++) { const t = i * .35, d = r(i, 90, 190); put('shard', 930 + Math.cos(t) * d, 300 + Math.sin(t) * d, r(i + 5, 18, 38), r(i + 5, 18, 38), [1, .22, .18], 1, false, r(i + 3, 0, 6)); }
  // New Year
  const DOTS = { 2: ['01110', '10001', '00001', '00110', '01000', '10000', '11111'], 0: ['01110', '10001', '10011', '10101', '11001', '10001', '01110'], 7: ['11111', '00001', '00010', '00100', '01000', '01000', '01000'] };
  put('smoke', 1280, 460, 260, 260, [.3, .5, .9], .35, false); burst(1280, 460, 26, 105, 50, [.3, .65, 1]); burst(1280, 460, 14, 55, 40, [1, .8, .2]);
  [...'2027'].forEach((d, n) => DOTS[d].forEach((row, y) => [...row].forEach((on, x) => { if (on == 1) put('spark', 1105 + (n * 6 + x) * 15.4, 170 + y * 15.4, 25, 25, [[1, .3, .35], [1, .8, .2], [.35, .9, .45], [.3, .65, 1]][n]); })));
  // new level
  put('beam', 190, 940, 330, 600, G, .55); put('beam', 190, 930, 150, 620, L, .5); put('wave', 190, 1190, 400, 100, G, .8); put('glow', 190, 1180, 320, 110, L, .7);
  put('rays', 190, 880, 460, 460, G, .45); put('sigil', 190, 880, 300, 300, G, .85); put('glow', 190, 880, 300, 300, [1, .6, .15], .6); burst(190, 880, 24, 190, 56, G);
  // a key: struck, then broken
  const S = [.62, .72, 1.1], A = [.45, .7, 1];
  put('sigil', 560, 900, 400, 400, A, .6, true, .3); put('glow', 560, 900, 380, 380, A, .5); put('stone', 560, 900, 270, 270, S, 1, false); put('seams', 560, 900, 270, 270, G, .9);
  put('rays', 930, 930, 460, 460, G, .55); put('glow', 930, 930, 340, 340, G, .5);
  [[60, 45], [-15, 75], [-80, 25], [-45, -70], [50, -60]].forEach(([x, y], i) => put('stone' + (i + 1), 930 + x, 930 - y, 270, 270, S, .95, false, (i - 2) * .2));
  [-1, 0, 1].forEach(i => put('star', 930 + i * 92, 750 - (i ? 0 : 22), i ? 74 : 92, i ? 74 : 92, G, 1, false));
  // a legendary
  const O = [1, .5, 0];
  put('beam', 1290, 900, 260, 660, O, .8); put('beam', 1290, 900, 90, 680, L, .8); put('rays', 1290, 920, 420, 420, O, .6); put('sigil', 1290, 920, 260, 260, O, .9, true, .2); put('glow', 1290, 920, 260, 260, O, .8);
  const raw = Buffer.alloc(H * (W * 3 + 1)); for (let y = 0; y < H; y++) for (let x = 0; x < W * 3; x++) raw[y * (W * 3 + 1) + 1 + x] = clamp(C[y * W * 3 + x]) * 255;
  const tb = [...Array(256)].map((_, n) => { for (let k = 0; k < 8; k++) n = n & 1 ? 0xedb88320 ^ (n >>> 1) : n >>> 1; return n >>> 0; });
  const crc = b => { let c = ~0; for (const x of b) c = tb[(c ^ x) & 255] ^ (c >>> 8); return ~c >>> 0; };
  const chunk = (t, d) => { const b = Buffer.concat([Buffer.from(t), d]), o = Buffer.alloc(8 + b.length); o.writeUInt32BE(d.length); b.copy(o, 4); o.writeUInt32BE(crc(b), 4 + b.length); return o; };
  const ih = Buffer.alloc(13); ih.writeUInt32BE(W); ih.writeUInt32BE(H, 4); ih[8] = 8; ih[9] = 2;
  fs.writeFileSync(process.argv[2], Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ih), chunk('IDAT', zlib.deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]));
}
