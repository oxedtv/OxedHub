// Draws the textures of Oxed Screen VFX's milestones (Media/Textures/VFX).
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

fs.mkdirSync(OUT, { recursive: true });
for (const k in T) tga(k, T[k]);
console.log(Object.keys(T).length, 'textures in', OUT);

if (process.argv[2]) {
  const W = 1500, H = 620, C = new Float32Array(W * H * 3);
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) { const b = 0.2 + 0.05 * noise(x / 23 + 7 * Math.floor(y / 40)) - 0.06 * y / H; C.set([b * 1.05, b * 0.95, b * 0.9], (y * W + x) * 3); }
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
  // back to life
  put('rays', 190, 400, 460, 460, G, .3); put('beam', 190, 300, 330, 600, G, .55); put('beam', 190, 290, 150, 620, L, .8);
  put('wave', 190, 560, 330, 90, G, .8); put('wave', 190, 560, 210, 56, L, .6); put('glow', 190, 550, 300, 110, L, .7);
  for (let i = 0; i < 13; i++) put('feather', 190 + r(i, -170, 170), r(i + 50, 150, 540), r(i + 9, 32, 54), 0 || r(i + 9, 32, 54), [1, .98, .92], .95, false, r(i + 70, -1.5, 1.5));
  // new rank
  put('rays', 560, 300, 480, 480, N, .55); put('wave', 560, 300, 360, 360, N, .7); put('glow', 560, 300, 260, 260, N, .5);
  [0, 1, 2].forEach(i => put('chevron', 560, 360 - i * 52, 130 - i * 14, 130 - i * 14, i == 2 ? G : N, 1 - (2 - i) * .2, false));
  // player kill
  put('glow', 930, 300, 380, 380, D, .7); put('slash', 930, 300, 340, 340, [1, .5, .4], 1); put('slash', 930, 300, 340, 340, [1, .5, .4], 1, true, Math.PI / 2);
  for (let i = 0; i < 18; i++) { const t = i * .35, d = r(i, 90, 190); put('shard', 930 + Math.cos(t) * d, 300 + Math.sin(t) * d, r(i + 5, 18, 38), r(i + 5, 18, 38), [1, .22, .18], 1, false, r(i + 3, 0, 6)); }
  // round number
  put('rays', 1280, 260, 440, 440, G, .6); put('wave', 1280, 260, 330, 330, G, .5); put('band', 1280, 260, 430, 100, [0, 0, 0], .75, false);
  put('line', 1280, 215, 400, 8, G, 1); put('line', 1280, 305, 400, 8, G, 1);
  const raw = Buffer.alloc(H * (W * 3 + 1)); for (let y = 0; y < H; y++) for (let x = 0; x < W * 3; x++) raw[y * (W * 3 + 1) + 1 + x] = clamp(C[y * W * 3 + x]) * 255;
  const tb = [...Array(256)].map((_, n) => { for (let k = 0; k < 8; k++) n = n & 1 ? 0xedb88320 ^ (n >>> 1) : n >>> 1; return n >>> 0; });
  const crc = b => { let c = ~0; for (const x of b) c = tb[(c ^ x) & 255] ^ (c >>> 8); return ~c >>> 0; };
  const chunk = (t, d) => { const b = Buffer.concat([Buffer.from(t), d]), o = Buffer.alloc(8 + b.length); o.writeUInt32BE(d.length); b.copy(o, 4); o.writeUInt32BE(crc(b), 4 + b.length); return o; };
  const ih = Buffer.alloc(13); ih.writeUInt32BE(W); ih.writeUInt32BE(H, 4); ih[8] = 8; ih[9] = 2;
  fs.writeFileSync(process.argv[2], Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ih), chunk('IDAT', zlib.deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]));
}
