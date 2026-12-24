// What the snowman wears for each class: a thing on his head and a thing in
// his hand, modelled for gen-winter-textures.js, which draws them.
//   module.exports(tools) -> { mage: { hat, tool }, ... }
// Each: x, y, half, px, tall as in PARTS there; surf [[distance, stuff], ...];
// glow [[point, size, colour, strength], ...], light round something that
// shines. Winter.lua holds the same x, y, half and tall. Hats are modelled in
// the hat's own tilted space (y up from the brim), tools in the world's.
module.exports = ({ at, smin, seg, drum, hatSpace, smooth, clamp, mix3, TOP }) => {
  const { min, max, abs, sqrt, sin, cos, atan2, hypot, floor, PI, pow } = Math;
  const ell = (p, c, r) => { const x = p[0] - c[0], y = p[1] - c[1], z = p[2] - c[2], a = hypot(x / r[0], y / r[1], z / r[2]), b = hypot(x / r[0] ** 2, y / r[1] ** 2, z / r[2] ** 2); return b < 1e-6 ? -min(...r) : a * (a - 1) / b * 0.9; };
  const sph = (p, c, r) => hypot(p[0] - c[0], p[1] - c[1], p[2] - c[2]) - r;
  const box = (p, c, h, r = 0.01) => { const x = abs(p[0] - c[0]) - h[0] + r, y = abs(p[1] - c[1]) - h[1] + r, z = abs(p[2] - c[2]) - h[2] + r; return hypot(max(x, 0), max(y, 0), max(z, 0)) + min(max(x, y, z), 0) - r; };
  const chain = (p, pts, k = 0.015) => { let d = 9; for (let i = 1; i < pts.length; i++) d = smin(d, seg(p, pts[i - 1], pts[i], pts[i - 1][3], pts[i][3]), k); return d; };
  const both = p => [abs(p[0]), p[1], p[2]];
  const spin = (p, c, a) => { const x = p[0] - c[0], y = p[1] - c[1]; return [x * cos(a) + y * sin(a), -x * sin(a) + y * cos(a), p[2] - c[2]]; };
  const leaf = (p, c, a, l, w) => { const d = sph(p, c, l); if (d > l) return d; const q = spin(p, c, a), v = q[0] / l; return max(abs(q[1]) - w * max(0, 1 - v * v), abs(q[2] - 0.25 * abs(q[1])) - 0.007, abs(q[0]) - l) * 0.6; };
  const ring = (p, r, y, a, b = a) => { const u = hypot(p[0], p[2]) - r; return (hypot(u / a, (p[1] - y) / b) - 1) * min(a, b) * 0.9; };
  const inHat = f => p => f(hatSpace(p));

  // ── Stuff ─────────────────────────────────────────────────────────────────
  const metal = (c, dust = 0.5, wear = 1) => ({ c: p => { const n = 1 + at(p, 9, 33) * 0.5 * wear + at(p, 48, 35) * 0.35 * wear; return c.map(v => v * n); }, metal: 1, spec: 0.7, tight: 34, dust, bump: q => at(q, 26, 5) * 0.004 * wear });
  const cloth = (c, dust = 0.4) => ({ c: p => { const n = 1 + at(p, 6, 19) * 0.45 + at(p, 95, 9) * 0.4; return (typeof c === 'function' ? c(p) : c).map(v => v * n); }, spec: 0.03, tight: 5, soft: 0.1, dust, bump: q => at(q, 80, 5) * 0.004 + at(q, 7, 8) * 0.012 });
  const wood = (a = [0.13, 0.08, 0.045], b = [0.33, 0.21, 0.12]) => ({ c: p => mix3(a, b, clamp(0.5 + at([p[0], p[1] * 0.25, p[2]], 60, 6) * 1.6 + at(p, 9, 12) * 0.6)), spec: 0.08, tight: 12, dust: 0.3, bump: q => at([q[0], q[1] * 0.2, q[2]], 70, 5) * 0.006 });
  const bone = (tip = 0.3) => ({ c: p => mix3([0.50, 0.40, 0.27], [0.80, 0.72, 0.56], clamp(0.5 + at(p, 11, 3) * 1.3)).map(v => v * (1 - tip * 0.3)), spec: 0.2, tight: 16, dust: 0.45, bump: q => at([q[0] * 0.6, q[1], q[2]], 42, 5) * 0.006 });
  const horn = (a, b) => ({ c: p => mix3(a, b, clamp(0.5 + at(p, 13, 3) * 1.5)), spec: 0.35, tight: 22, dust: 0.4, bump: q => sin(hypot(q[0], q[1] - 2.4) * 120) * 0.0022 });
  const lit = (c, k = 1.6) => ({ c: () => c.map(v => v * 0.4), spec: 0.8, tight: 40, glow: c.map(v => v * k), dust: 0 });
  const fur = (a, b) => ({ c: p => mix3(a, b, clamp(0.5 + at([p[0], p[1] * 0.35, p[2]], 40, 6) * 1.5 + at(p, 7, 2) * 0.8)), spec: 0.02, tight: 5, soft: 0.2, dust: 0.7, bump: q => at([q[0], q[1] * 0.3, q[2]], 48, 5) * 0.028 + at([q[0], q[1] * 0.3, q[2]], 95, 7) * 0.012 });
  const STEEL = metal([0.20, 0.215, 0.24], 0.3), GOLD = metal([0.56, 0.30, 0.055], 0.2), DARK = metal([0.035, 0.042, 0.06], 0.3), SILVER = metal([0.34, 0.36, 0.40], 0.2);
  const LEATHER = cloth([0.13, 0.065, 0.032], 0.15), BONE = bone();

  // ── Shapes used by more than one ──────────────────────────────────────────
  // The head in hat space, near enough; a shell over it, open at the face.
  const HEAD = [-0.015, -0.255, 0.02];
  const helm = (q, r = 0.40) => {
    const y = HEAD[1], x = q[0] - HEAD[0], z = q[2] - HEAD[2], d = max(ell(q, HEAD, [r, r * 1.04, r]), -sph(q, HEAD, r - 0.035));
    const cut = -0.015 - 0.33 * smooth(0.20, 0.08, z);   // up over the brow, down behind the cheeks
    return max(d, (cut - q[1]) * 0.6);
  };
  const helmRim = (q, r = 0.40, w = 0.018) => { const z = q[2] - HEAD[2], cut = -0.015 - 0.33 * smooth(0.20, 0.08, z); return (hypot(max(abs(sph(q, HEAD, r - 0.012)) - 0.012, 0), (q[1] - cut) * 0.62) - w) * 0.6; };
  const hood = q => {   // cloth over all of the head, a peak at the back, the face free
    const x = q[0] - HEAD[0], y = q[1] - HEAD[1], z = q[2] - HEAD[2], a = atan2(y, x);
    const fold = 0.012 * sin(a * 7 + z * 8) + 0.008 * sin(y * 24 + x * 6);
    let d = ell(q, [HEAD[0], HEAD[1] + 0.005, HEAD[2] - 0.05], [0.435, 0.455, 0.45]);
    d = smin(d, seg(q, [0, 0.05, -0.1], [0.05, 0.27, -0.3], 0.2, 0.03), 0.12);
    d = smin(d, ell(q, [HEAD[0], HEAD[1] - 0.29, 0], [0.45, 0.13, 0.40]), 0.08) + fold;
    d = max(d, -sph(q, HEAD, 0.385));
    const face = hypot(x / 0.285, (y - 0.0) / (y > 0 ? 0.265 : 0.36)) - 1;
    return max(d, z > 0 ? -face * 0.25 : -9, -0.55 - q[1]) * 0.75;
  };
  const hoodRim = q => { const x = q[0] - HEAD[0], y = q[1] - HEAD[1], z = q[2] - HEAD[2]; if (z < 0.05) return 0.3 - z; const f = (hypot(x / 0.285, y / (y > 0 ? 0.265 : 0.36)) - 1) * 0.27; return max(hypot(f, ell(q, [HEAD[0], HEAD[1] + 0.005, HEAD[2] - 0.05], [0.425, 0.445, 0.44]) * 0.8) - 0.02, -0.52 - q[1]) * 0.7; };
  // A shaft beside him, planted in the snow, through his hand.
  const X = -1.03, Z = 0.13;
  const staff = (p, top, r = 0.026, knob = 0.004) => seg(p, [X + 0.05, -0.1, Z], [X, top, Z], r, r) + at([p[0], p[1] * 0.5, p[2]], 22, 4) * knob * 4;
  const grip = (p, y0, y1, r = 0.033) => (max(hypot(p[0] - X, p[2] - Z) - r - 0.004 * sin(p[1] * 150 + (p[0] - X) * 60), y0 - p[1], p[1] - y1)) * 0.8;
  const claws = (p, y, r, n = 4) => { let d = 9; for (let i = 0; i < n; i++) { const a = i / n * 2 * PI + 0.5, c = cos(a), s = sin(a) * 0.9; d = min(d, chain(p, [[X, y - r * 1.4, Z, 0.022], [X + c * r * 1.1, y - r * 0.6, Z + s * r * 1.1, 0.02], [X + c * r * 1.15, y + r * 0.35, Z + s * r * 1.15, 0.014], [X + c * r * 0.75, y + r * 1.25, Z + s * r * 0.75, 0.004]])); } return d; };
  const gem = (p, c, r, tall) => { const q = [p[0] - c[0], p[1] - c[1], p[2] - c[2]], a = atan2(q[2], q[0]) + 0.35, F = PI / 3, b = abs((((a + F / 2) % F) + F) % F - F / 2), w = hypot(q[0], q[2]) * cos(b); return max(w - r, (w * tall / r + abs(q[1]) - tall) * 0.42) * 0.9; };

  const HAT = { x: 0.015, y: 2.62, half: 0.62, px: 256 };
  const LONG = { x: -1.05, y: 1.5, half: 0.75, px: 128, tall: 2 };   // 1.5 wide, from the ground to 3.0
  const HELD = { x: -1.05, y: 2.1, half: 0.5, px: 128, tall: 2 };    // 1.0 wide, 1.1 to 3.1

  const heaped = (x, w) => [p => (ell(p, [x, 0.0, Z], [w, 0.075, w * 0.8]) + at(p, 8, 4) * 0.03 + at(p, 19, 6) * 0.012) * 0.8, 'snow'];

  const O = {};

  // Horned helm, a two-handed axe.
  O.warrior = {
    hat: { ...HAT, half: 0.7, surf: [
      [inHat(q => min(helm(q), max(sph(q, HEAD, 0.425), abs(q[0] - HEAD[0]) - 0.03, -0.01 - q[1]) * 0.8)), STEEL],
      [inHat(q => min(helmRim(q, 0.405, 0.024), box(q, [-0.01, -0.085, 0.375], [0.024, 0.085, 0.014], 0.01))), metal([0.21, 0.12, 0.055], 0.2)],
      [inHat(q => chain(both(q), [[0.34, -0.06, 0, 0.085], [0.50, -0.02, 0.02, 0.075], [0.60, 0.13, 0.04, 0.052], [0.60, 0.30, 0.05, 0.028], [0.54, 0.42, 0.05, 0.005]], 0.03) + sin(hypot(q[0], q[1]) * 90) * 0.0025), BONE],
      [inHat(q => { const b = both(q); let d = max(hypot(b[1] + 0.05, b[2]) - 0.098, abs(b[0] - 0.385) - 0.03); for (let i = -1; i < 2; i++) d = min(d, sph(b, [0.2 + i * 0.11, 0.022 - abs(i) * 0.004, 0.30 - 0.08 * i], 0.017)); return d * 0.85; }), GOLD]] },
    tool: { ...LONG, surf: [
      heaped(X + 0.05, 0.19),
      [p => staff(p, 2.72, 0.027), wood()], [p => grip(p, 1.72, 2.08), LEATHER],
      [p => { const q = [p[0] - X, p[1] - 2.44, p[2] - Z], r = hypot(q[0], q[1]); return max(r - 0.34, 0.235 - hypot(q[0], abs(q[1]) - 0.335), abs(q[2]) - mix(0.028, 0.002, r / 0.34)) * 0.7; }, STEEL],
      [p => min(max(hypot(p[0] - X, p[2] - Z) - 0.05, abs(p[1] - 2.44) - 0.12), seg(p, [X, 2.68, Z], [X, 2.84, Z], 0.035, 0.002)) * 0.9, metal([0.21, 0.12, 0.055], 0.2)]] },
  };
  function mix(a, b, t) { return a + (b - a) * clamp(t); }

  // A winged golden helm, a war hammer.
  const wing = q => { const b = both(q); let d = 9; for (let i = 0; i < 5; i++) { const a = 1.30 - i * 0.27, l = 0.23 - i * 0.026, c = [0.385 + cos(a) * l, -0.03 + sin(a) * l, 0.02 - i * 0.013], s = spin(b, c, a), t = clamp(s[0] / l * 0.5 + 0.5), w = 0.046 * pow(sin(PI * clamp(0.12 + t * 0.86)), 0.6); d = min(d, max(hypot(max(abs(s[0]) - l, 0), max(abs(s[1]) - w, 0)) - 0.004, abs(s[2]) - 0.014 + 0.18 * abs(s[1]))); } return d * 0.7; };
  O.paladin = {
    hat: { ...HAT, half: 0.7, surf: [
      [inHat(q => helm(q)), SILVER],
      [inHat(q => min(helmRim(q, 0.405, 0.026), max(sph(q, HEAD, 0.455 + 0.05 * smooth(0.1, -0.2, q[2])), abs(q[0] - HEAD[0]) - 0.022, 0.0 - q[1]) * 0.8, max(hypot(abs(q[0]) - 0.39, q[1] + 0.03, q[2]) - 0.075, -9))), GOLD],
      [inHat(wing), metal([0.62, 0.36, 0.08], 0.15)],
      [inHat(q => ell(q, [-0.012, 0.045, 0.32], [0.045, 0.06, 0.03])), lit([0.25, 0.6, 1.0], 1.2)]],
      glow: [[[-0.005, 2.53, 0.36], 0.11, [0.45, 0.75, 1], 0.5]] },
    tool: { ...LONG, surf: [
      heaped(X + 0.05, 0.19),
      [p => staff(p, 2.6, 0.028), wood([0.09, 0.05, 0.03], [0.22, 0.12, 0.06])], [p => grip(p, 1.72, 2.08), cloth([0.03, 0.08, 0.28], 0.1)],
      [p => box(p, [X, 2.55, Z], [0.24, 0.125, 0.12], 0.03), SILVER],
      [p => min(box(p, [X - 0.2, 2.55, Z], [0.03, 0.145, 0.14], 0.015), box(p, [X + 0.2, 2.55, Z], [0.03, 0.145, 0.14], 0.015), box(p, [X, 2.55, Z], [0.035, 0.145, 0.14], 0.015), seg(p, [X, 2.66, Z], [X, 2.8, Z], 0.045, 0.004), sph(p, [X + 0.0, 2.36, Z], 0.045)), GOLD],
      [p => min(ell(p, [X - 0.105, 2.55, Z + 0.12], [0.03, 0.06, 0.02]), ell(p, [X + 0.105, 2.55, Z + 0.12], [0.03, 0.06, 0.02])), lit([1, 0.78, 0.3], 1.3)]],
      glow: [[[X, 2.55, Z], 0.3, [1, 0.85, 0.45], 0.28]] },
  };

  // A ranger's cap with a feather, a bow.
  const BOW = [[-0.93, 1.0, 0.008], [-1.0, 1.08, 0.014], [-1.13, 1.34, 0.022], [-1.16, 1.62, 0.028], [-1.06, 1.93, 0.032], [-1.16, 2.24, 0.028], [-1.13, 2.52, 0.022], [-1.0, 2.78, 0.014], [-0.93, 2.86, 0.008]].map(b => [b[0], b[1], Z, b[2]]);
  O.hunter = {
    hat: { ...HAT, half: 0.62, surf: [
      [inHat(q => { const a = atan2(q[2], q[0]), r = hypot(q[0], q[2] / 1.1), up = 0.13 * pow(clamp(r / 0.40), 3) * (0.35 + 0.65 * abs(cos(a))) * smooth(0.40, 0.1, q[2]) - 0.02 * smooth(0.2, 0.42, q[2]); let d = drum(r, q[1] - up, 0.41, -0.012, 0.012, 0.011); d = smin(d, ell(q, [0, 0.03, -0.01], [0.27, 0.20, 0.28]), 0.03); return smin(d, seg(q, [0.02, 0.12, 0], [-0.10, 0.31, -0.20], 0.17, 0.035), 0.08) * 0.75; }), cloth([0.045, 0.15, 0.04])],
      [inHat(q => max(ell(q, [0, 0.03, -0.01], [0.286, 0.214, 0.296]), abs(q[1] - 0.055 - 0.02 * q[0]) - 0.028) * 0.8), LEATHER],
      [inHat(q => { const s = [q[0] - 0.24, q[1] - 0.05, q[2] - 0.06], t = clamp(s[1] / 0.42), cx = 0.10 * t + 0.10 * t * t, w = 0.055 * sin(PI * pow(clamp(t * 0.93 + 0.07), 0.7)) + 0.004, x = s[0] - cx, barb = 0.008 * abs(sin((s[1] - abs(x) * 0.8) * 75)); return max(hypot(max(abs(x) - w + barb, 0), max(0, -s[1], s[1] - 0.42)), abs(s[2] + 0.1 * t) - 0.009) * 0.5 - 0.002; }), { c: p => mix3([0.42, 0.02, 0.015], [0.75, 0.13, 0.04], clamp((p[1] - 2.5) * 2.2)), spec: 0.12, tight: 12, soft: 0.2, dust: 0.25 }]] },
    tool: { ...HELD, y: 1.93, half: 0.52, surf: [
      [p => chain(p, BOW, 0.03), wood([0.20, 0.10, 0.04], [0.45, 0.26, 0.11])], [p => (sph([p[0], p[1] * 0.34 + 1.93 * 0.66, p[2]], [-1.065, 1.93, Z], 0.05)) * 0.9, LEATHER],
      [p => min(seg(p, BOW[0], BOW[8], 0.0055, 0.0055)), { c: () => [0.75, 0.70, 0.58], spec: 0.1, tight: 10, dust: 0 }],
      [p => min(ell(p, [-1.145, 1.5, Z], [0.034, 0.045, 0.034]), ell(p, [-1.145, 2.37, Z], [0.034, 0.045, 0.034])), GOLD]] },
  };

  // A hood, a dagger that has been dipped in something.
  O.rogue = {
    hat: { ...HAT, y: 2.36, half: 0.60, fixed: true, over: ['scarf'], surf: [[inHat(hood), cloth([0.050, 0.046, 0.055], 0.45)], [inHat(hoodRim), cloth([0.36, 0.27, 0.035], 0.4)]] },
    tool: { ...HELD, y: 2.2, half: 0.42, surf: [
      [p => { const y = p[1] - 2.12, w = 0.068 * (1 - pow(clamp(y / 0.72), 2.4)) + 0.012 * sin(y * 17) * (1 - clamp(y / 0.72)), x = p[0] - X - 0.012 * sin(y * 17); return max(abs(x) + abs(p[2] - Z) * 2.6 - w, -y, y - 0.72) * 0.35; }, SILVER],
      [p => { const y = p[1] - 2.12, x = p[0] - X - 0.012 * sin(y * 17); return max(abs(x) - 0.012, abs(p[2] - Z) - 0.027, 0.03 - y, y - 0.5) * 0.6; }, lit([0.35, 1, 0.15], 0.9)],
      [p => min(chain([X + abs(p[0] - X), p[1], p[2]], [[X, 2.1, Z, 0.035], [X + 0.11, 2.12, Z, 0.027], [X + 0.17, 2.18, Z, 0.008]]), sph(p, [X, 1.74, Z], 0.042)), GOLD], [p => grip(p, 1.76, 2.08, 0.028), LEATHER]],
      glow: [[[X, 2.4, Z], 0.16, [0.5, 1, 0.3], 0.28]] },
  };

  // A mitre, a staff with a halo.
  O.priest = {
    hat: { ...HAT, y: 2.72, half: 0.56, surf: (() => {
      const arch = (q, g) => { const y = q[1] - 0.10, k = clamp(q[1] / 0.62); return max(hypot(abs(q[0]) + 0.26, max(y, 0)) - 0.548 - g, -0.01 - q[1] - g, abs(q[2]) - 0.275 + 0.235 * k - g + 0.35 * max(0, 1 - k) * q[0] * q[0]) * 0.75; };
      return [[inHat(q => arch(q, 0) - 0.008), cloth([0.78, 0.76, 0.72], 0.3)],
        [inHat(q => max(arch(q, 0.008) - 0.008, min(abs(q[1] - 0.04) - 0.045, abs(q[0]) - 0.03, -(hypot(abs(q[0]) + 0.26, max(q[1] - 0.10, 0)) - 0.515))) * 0.8), GOLD],
        [inHat(q => { const a = atan2(q[1] - 0.25, q[0]), r = hypot(q[0], q[1] - 0.25); return max(r - 0.095 - 0.035 * pow(abs(cos(a * 4)), 3), abs(q[2] - 0.165) - 0.045) * 0.6; }), GOLD],
        [inHat(q => ell(q, [0, 0.25, 0.215], [0.045, 0.045, 0.03])), lit([1, 0.85, 0.45], 1.4)]];
    })(), glow: [[[0.03, 2.72, 0.25], 0.17, [1, 0.9, 0.6], 0.45]] },
    tool: { ...LONG, surf: [
      heaped(X + 0.05, 0.19),
      [p => staff(p, 2.3, 0.025), wood([0.45, 0.40, 0.33], [0.72, 0.66, 0.56])],
      [p => { const q = [p[0] - X, p[1] - 2.56, p[2] - Z], r = hypot(q[0], q[1]); let d = hypot(r - 0.22, q[2]) - 0.026; for (let i = 0; i < 8; i++) { const a = i * PI / 4, c = cos(a), s = sin(a); if (i === 6) continue; d = min(d, seg(q, [c * 0.23, s * 0.23, 0], [c * 0.34, s * 0.34, 0], 0.024, 0.002)); } return min(d, chain(p, [[X, 2.14, Z, 0.036], [X, 2.24, Z, 0.05], [X, 2.34, Z, 0.022]]), max(hypot(p[0] - X, p[2] - Z) - 0.036, abs(p[1] - 1.66) - 0.03)); }, GOLD],
      [p => sph(p, [X, 2.56, Z], 0.105), lit([1, 0.9, 0.55], 1.5)]],
      glow: [[[X, 2.56, Z], 0.34, [1, 0.92, 0.62], 0.75]] },
  };

  // A crowned helm of black steel, a runeblade.
  const RUNE = [0.25, 0.75, 1];
  O.deathknight = {
    hat: { ...HAT, half: 0.62, surf: [
      [inHat(q => { let d = helm(q, 0.405); for (let i = 0; i < 7; i++) { const a = PI / 2 + (i - 3) * 0.52, c = cos(a), s = sin(a), h = 0.40 - 0.06 * abs(i - 3) + (i % 2 ? -0.06 : 0); d = min(d, max(seg(q, [c * 0.29, 0.0, s * 0.30], [c * 0.38, h, s * 0.33], 0.062, 0.002), -9)); } return d * 0.85; }), DARK],
      [inHat(q => min(helmRim(q, 0.415, 0.028), ring(q, 0.325, 0.03, 0.03, 0.035))), metal([0.10, 0.12, 0.16], 0.3)],
      [inHat(q => { const b = both(q); return min(ell(q, [0, 0.05, 0.345], [0.032, 0.055, 0.03]), ell(b, [0.17, 0.045, 0.29], [0.016, 0.032, 0.022])); }), lit(RUNE, 1.5)]],
      glow: [[[0.01, 2.53, 0.38], 0.16, [0.4, 0.8, 1], 0.6]] },
    tool: { ...HELD, y: 2.2, half: 0.46, surf: [
      [p => { const y = p[1] - 2.14, k = clamp(y / 0.92), tip = smooth(0.92, 0.72, y), x = p[0] - X, w = (0.088 + 0.03 * abs(((y * 5.2) % 1 + 1) % 1 - 0.2) * smooth(0.6, 0, k)) * tip; return max(abs(x) + abs(p[2] - Z) * 2.4 - w, -y, y - 0.93) * 0.35; }, metal([0.10, 0.12, 0.155], 0.2)],
      [p => { const y = p[1] - 2.14, x = p[0] - X, c = ((y / 0.13) % 1 + 1) % 1 - 0.5, i = floor(y / 0.13); if (y < 0.05 || y > 0.72) return 0.1 + max(0.05 - y, y - 0.72, 0); const u = (i % 2 ? 1 : -1) * x; const line = min(abs(x) - 0.006, max(abs(u - c * 0.07) - 0.007, abs(c) - 0.36)); return max(line, abs(p[2] - Z) - 0.042, abs(x) - 0.034) * 0.55; }, lit(RUNE, 1.6)],
      [p => min(chain([X + abs(p[0] - X), p[1], p[2]], [[X, 2.1, Z, 0.05], [X + 0.12, 2.12, Z, 0.04], [X + 0.2, 2.07, Z, 0.03], [X + 0.25, 2.16, Z, 0.004]], 0.02), sph(p, [X, 1.68, Z], 0.05)), DARK],
      [p => ell(p, [X, 2.115, Z + 0.035], [0.045, 0.05, 0.035]), BONE], [p => grip(p, 1.7, 2.06, 0.03), LEATHER]],
      glow: [[[X, 2.5, Z], 0.24, [0.4, 0.8, 1], 0.55], [[X, 2.75, Z], 0.18, [0.4, 0.8, 1], 0.35]] },
  };

  // A wolf's pelt with the head still on it, a totem.
  const TX = -1.10, TZ = 0.16;
  O.shaman = {
    hat: { ...HAT, y: 2.55, half: 0.60, fixed: true, surf: [
      [inHat(q => { const b = both(q); let d = helm(q, 0.425); d = smin(d, ell(q, [-0.005, 0.10, 0.10], [0.27, 0.19, 0.27]), 0.08); d = smin(d, ell(q, [0, 0.085, 0.36], [0.115, 0.085, 0.19]), 0.07); d = smin(d, max(seg(b, [0.17, 0.2, 0.02], [0.25, 0.46, 0.0], 0.095, 0.006), -9), 0.03); d = max(d, -seg(b, [0.185, 0.22, 0.12], [0.245, 0.42, 0.06], 0.06, 0.004)); return (d + at([q[0], q[1] * 0.5, q[2]], 14, 3) * 0.035) * 0.65; }), fur([0.10, 0.085, 0.075], [0.42, 0.37, 0.32])],
      [inHat(q => ell(q, [0, 0.115, 0.55], [0.045, 0.034, 0.03])), { c: () => [0.02, 0.02, 0.022], spec: 0.6, tight: 24, dust: 0.1 }],
      [inHat(q => { const b = both(q); return min(seg(b, [0.07, 0.035, 0.47], [0.075, -0.05, 0.48], 0.02, 0.002), seg(b, [0.095, 0.04, 0.38], [0.10, -0.02, 0.39], 0.015, 0.002)); }), BONE],
      [inHat(q => ell(both(q), [0.115, 0.185, 0.325], [0.034, 0.02, 0.025])), lit([0.3, 0.75, 1], 1.5)]],
      glow: [[[-0.10, 2.65, 0.4], 0.07, [0.5, 0.85, 1], 0.5], [[0.14, 2.68, 0.4], 0.07, [0.5, 0.85, 1], 0.5]] },
    tool: { x: -1.13, y: 0.9, half: 0.5, px: 128, tall: 2, surf: [
      heaped(TX, 0.34),
      [p => { const q = [p[0] - TX, p[1], p[2] - TZ], a = atan2(q[2], q[0]), r = hypot(q[0], q[2]), y = q[1]; const w = 0.155 - 0.014 * smooth(0.016, 0.0, abs(((y / 0.42) % 1 + 1) % 1 - 0.5) * 0.42) * 1.6 + 0.006 * sin(a * 6); let d = max(r - w, y - 1.38, -0.1 - y); d = smin(d, box(q, [0, 1.17, -0.02], [0.33 - 0.12 * abs(y - 1.17), 0.075, 0.035], 0.02), 0.02);
        for (const f of [0.44, 0.88]) { const b = [abs(q[0]), y - f, q[2]]; d = max(d, -ell(b, [0.062, 0.05, 0.16], [0.04, 0.032, 0.05]), -ell(b, [0, -0.085, 0.165], [0.085, 0.03, 0.05])); d = smin(d, ell(b, [0, 0.0, 0.16], [0.026, 0.055, 0.045]), 0.015); d = smin(d, ell(b, [0.06, 0.1, 0.13], [0.065, 0.022, 0.04]), 0.015); } return d * 0.75; }, { ...wood([0.16, 0.09, 0.05], [0.42, 0.27, 0.15]), c: p => { const v = clamp(0.5 + at([p[0], p[1] * 0.25, p[2]], 40, 6) * 1.6), y = p[1], b = abs(p[0] - TX) > 0.17 ? (floor(y * 26 + abs(p[0] - TX) * 22) % 2 ? [0.02, 0.13, 0.36] : [0.55, 0.47, 0.32]) : null; return b || mix3([0.15, 0.085, 0.05], [0.42, 0.27, 0.15], v); } }],
      [p => { let d = 9; for (const f of [0.44, 0.88]) d = min(d, ell([abs(p[0] - TX), p[1] - f, p[2] - TZ], [0.062, 0.05, 0.118], [0.032, 0.024, 0.02])); return d; }, lit([0.3, 0.75, 1], 1.7)],
      [p => { const q = [p[0] - TX, p[1] - 1.40, p[2] - TZ], n = at([q[0], q[1] - 3, q[2]], 14, 6) * 0.05; return min(ell(q, [0, 0.07, 0], [0.075, 0.10, 0.075]), seg(q, [0.0, 0.1, 0], [0.03, 0.25, 0], 0.045, 0.003), seg(q, [-0.05, 0.05, 0], [-0.075, 0.17, 0], 0.03, 0.002)) * 0.7 + n * 0.6; }, lit([0.25, 0.7, 1], 1.6)]],
      glow: [[[TX, 1.5, TZ], 0.25, [0.4, 0.8, 1], 0.6], [[TX, 0.93, TZ], 0.12, [0.4, 0.8, 1], 0.4], [[TX, 0.49, TZ], 0.12, [0.4, 0.8, 1], 0.4]] },
  };

  // The pointed hat, a staff with a crystal of ice.
  O.mage = {
    hat: { ...HAT, y: 2.78, half: 0.62, surf: [
      [inHat(q => { const r = hypot(q[0], q[2]), a = atan2(q[2], q[0]), w = 0.022 * sin(a * 2 + 0.7) + 0.014 * sin(a * 3) + 0.03 * pow(clamp(r / 0.5), 3) * abs(cos(a)); const fold = 0.014 * sin(q[1] * 34 + a * 2) * smooth(0.08, 0.25, q[1]); return (smin(drum(r, q[1] - w, 0.50, -0.012, 0.014, 0.012), chain(q, [[0, -0.02, 0, 0.27], [0.0, 0.2, 0, 0.185], [0.03, 0.42, -0.01, 0.105], [0.13, 0.60, 0, 0.055], [0.27, 0.66, 0.03, 0.012]], 0.05), 0.05) + fold) * 0.72; }), cloth(p => { const q = hatSpace(p), a = atan2(q[2], q[0]) * 1.15 + q[1] * 0.6, u = a / 0.55, v = q[1] / 0.17, i = floor(u + (floor(v) % 2) * 0.5), x = (u + (floor(v) % 2) * 0.5 - i - 0.5) * 0.13, y = (v - floor(v) - 0.5) * 0.17, t = atan2(y, x), s = hypot(x, y) / (0.021 + 0.017 * pow(abs(cos(t * 2.5)), 2)); return q[1] > 0.16 && s < 1 ? [0.85, 0.62, 0.18] : [0.035, 0.075, 0.30]; })],
      [inHat(q => max(hypot(q[0], q[2]) - 0.268 + q[1] * 0.12, abs(q[1] - 0.075) - 0.034) * 0.85), GOLD],
      [inHat(q => gem(q, [0.02, 0.08, 0.275], 0.034, 0.05)), lit([0.35, 0.8, 1], 1.3)]],
      glow: [[[0.03, 2.56, 0.32], 0.09, [0.5, 0.85, 1], 0.5]] },
    tool: { ...LONG, surf: [
      heaped(X + 0.05, 0.19),
      [p => staff(p, 2.3, 0.027, 0.006), wood([0.10, 0.065, 0.055], [0.27, 0.17, 0.12])], [p => min(claws(p, 2.46, 0.12), max(hypot(p[0] - X, p[2] - Z) - 0.038, abs(p[1] - 1.7) - 0.03)), SILVER],
      [p => min(gem(p, [X, 2.56, Z], 0.088, 0.24), gem(spin(p, [X + 0.09, 2.47, Z + 0.02], -0.45), [0, 0, 0], 0.036, 0.12), gem(spin(p, [X - 0.09, 2.46, Z + 0.02], 0.45), [0, 0, 0], 0.034, 0.11)), lit([0.3, 0.72, 1], 1.0)]],
      glow: [[[X, 2.56, Z], 0.34, [0.45, 0.8, 1], 0.7]] },
  };

  // A horned hood, a staff with a skull that burns green.
  const FEL = [0.35, 1, 0.12];
  O.warlock = {
    hat: { ...HAT, y: 2.46, half: 0.68, fixed: true, over: ['scarf'], surf: [
      [inHat(hood), cloth([0.095, 0.035, 0.15], 0.4)], [inHat(hoodRim), cloth([0.30, 0.20, 0.42], 0.4)],
      [inHat(q => chain(both(q), [[0.27, 0.05, -0.02, 0.075], [0.43, 0.16, 0.0, 0.065], [0.53, 0.32, 0.03, 0.046], [0.51, 0.49, 0.06, 0.026], [0.42, 0.61, 0.08, 0.004]], 0.03) + sin(hypot(q[0], q[1]) * 95) * 0.003), horn([0.06, 0.045, 0.05], [0.24, 0.18, 0.17])],
      [inHat(q => ell(q, [0, 0.065, 0.345], [0.03, 0.05, 0.03])), lit(FEL, 1.5)]],
      glow: [[[0.01, 2.55, 0.38], 0.12, [0.5, 1, 0.3], 0.55]] },
    tool: { ...LONG, surf: [
      heaped(X + 0.05, 0.19),
      [p => staff(p, 2.4, 0.027, 0.007), wood([0.05, 0.04, 0.045], [0.15, 0.11, 0.12])],
      [p => { const q = [abs(p[0] - X), p[1] - 2.44, p[2] - Z]; let d = smin(ell(q, [0, 0.03, 0], [0.13, 0.125, 0.14]), box(q, [0, -0.09, 0.05], [0.068, 0.055, 0.065], 0.03), 0.04); d = max(d, -ell(q, [0.052, 0.005, 0.135], [0.038, 0.036, 0.06]), -ell(q, [0, -0.045, 0.15], [0.016, 0.026, 0.05])); return max(d, -max(abs(((q[0] / 0.026) % 1) - 0.5) * 0.026 - 0.003 + 0.0, abs(q[1] + 0.12) - 0.02, 0.09 - q[2])) * 0.8; }, BONE],
      [p => ell([abs(p[0] - X), p[1], p[2]], [0.052, 2.445, Z + 0.095], [0.026, 0.026, 0.02]), lit(FEL, 1.8)],
      [p => { const q = [p[0] - X, p[1] - 2.54, p[2] - Z], n = at([q[0], q[1] - 3, q[2]], 13, 6) * 0.05; return min(ell(q, [0, 0.055, -0.03], [0.095, 0.075, 0.09]), seg(q, [0.01, 0.06, -0.02], [0.05, 0.30, -0.02], 0.055, 0.003), seg(q, [-0.06, 0.04, -0.02], [-0.10, 0.19, -0.02], 0.036, 0.002), seg(q, [0.075, 0.04, -0.02], [0.125, 0.15, -0.02], 0.03, 0.002)) * 0.7 + n * 0.6; }, lit(FEL, 1.4)],
      [p => chain([X + abs(p[0] - X), p[1], p[2]], [[X, 2.24, Z, 0.04], [X + 0.1, 2.27, Z, 0.022], [X + 0.17, 2.38, Z, 0.004]]), DARK]],
      glow: [[[X, 2.62, Z], 0.32, [0.5, 1, 0.3], 0.65]] },
  };

  // A straw hat, a bamboo staff with a gourd of something warming.
  O.monk = {
    hat: { ...HAT, y: 2.60, half: 0.62, surf: [
      [inHat(q => { const r = hypot(q[0], q[2]), y = 0.335 * (1 - r / 0.56) - 0.015 * sin(clamp(r / 0.56) * PI); return max(abs(q[1] - y) - 0.016 + 0.0025 * sin(r * 190), r - 0.555 - 0.006 * sin(atan2(q[2], q[0]) * 60)) * 0.72; }), { c: p => { const q = hatSpace(p), r = hypot(q[0], q[2]), a = atan2(q[2], q[0]), k = 0.5 + 0.5 * sin(a * 90 + floor(r * 30) * PI); return mix3([0.42, 0.27, 0.09], [0.78, 0.59, 0.27], clamp(k * 0.55 + 0.25 + at(p, 10, 4))).map(v => v * (0.72 + 0.28 * abs(sin(r * 95)))); }, spec: 0.08, tight: 10, soft: 0.1, dust: 0.75 }],
      [inHat(q => { const r = hypot(q[0], q[2]), y = 0.335 * (1 - r / 0.56); return min(max(abs(q[1] - y - 0.004) - 0.02, abs(r - 0.30) - 0.022) * 0.7, sph(q, [0, 0.335, 0], 0.03)); }), cloth([0.42, 0.03, 0.025], 0.4)]] },
    tool: { ...LONG, surf: [
      heaped(X + 0.05, 0.19),
      [p => { const y = p[1], n = abs(((y / 0.36) % 1 + 1) % 1 - 0.5) * 0.36; return max(hypot(p[0] - X - 0.05 * (1 - y / 2.8), p[2] - Z) - 0.036 - 0.009 * smooth(0.02, 0.0, n) + 0.006 * smooth(0.012, 0.0, abs(n - 0.022)), y - 2.75, -0.1 - y) * 0.85; }, { c: p => mix3([0.26, 0.30, 0.07], [0.60, 0.55, 0.20], clamp(p[1] / 3 + at([p[0], p[1] * 0.2, p[2]], 40, 3) * 1.2)), spec: 0.25, tight: 18, dust: 0.3 }],
      [p => smin(ell(p, [X - 0.15, 2.08, Z + 0.05], [0.115, 0.125, 0.115]), ell(p, [X - 0.15, 2.25, Z + 0.05], [0.066, 0.075, 0.066]), 0.03), { c: p => mix3([0.42, 0.17, 0.05], [0.66, 0.33, 0.10], clamp(0.5 + at(p, 8, 3) * 1.4)), spec: 0.4, tight: 26, dust: 0.35 }],
      [p => min(ring([p[0] - X + 0.15, p[1] - 2.17, p[2] - Z - 0.05], 0.062, 0, 0.018), seg(p, [X - 0.15, 2.31, Z + 0.05], [X, 2.52, Z + 0.03], 0.008, 0.008), max(hypot(p[0] - X, p[2] - Z) - 0.048, abs(p[1] - 2.52) - 0.028), seg(p, [X - 0.13, 2.16, Z + 0.13], [X - 0.10, 1.93, Z + 0.14], 0.012, 0.018)), cloth([0.42, 0.03, 0.025], 0.1)],
      [p => seg(p, [X - 0.15, 2.31, Z + 0.05], [X - 0.15, 2.36, Z + 0.05], 0.026, 0.03), wood()]] },
  };

  // Antlers and a wreath, a staff the wood of which still grows.
  const LEAVES = [...Array(26)].map((_, i) => { const a = i / 26 * 2 * PI, j = i % 3; return [[cos(a) * 0.30, 0.0 + (j - 1) * 0.034, sin(a) * 0.31], a * 0.2 + [0.5, -0.4, 2.5][j] + i, 0.105]; });
  const GREEN = { c: p => mix3([0.03, 0.10, 0.02], [0.13, 0.27, 0.045], clamp(0.5 + at(p, 13, 6) * 2)), spec: 0.2, tight: 14, soft: 0.15, dust: 0.55 };
  O.druid = {
    hat: { ...HAT, y: 2.72, half: 0.66, surf: [
      [inHat(q => { const r = ring(q, 0.29, 0, 0.13, 0.10); if (r > 0.1) return r; let d = ring(q, 0.285, 0, 0.032); for (const l of LEAVES) d = min(d, leaf(q, l[0], l[1], l[2], 0.042)); return d; }), GREEN],
      [inHat(q => { let d = 9; for (let i = 0; i < 6; i++) { const a = 0.35 + i * 0.5; d = min(d, sph(q, [cos(a) * 0.345, 0.02 + 0.025 * sin(i * 5), sin(a) * 0.355], 0.026)); } return d; }), { c: () => [0.55, 0.015, 0.02], spec: 0.6, tight: 30, dust: 0.2 }],
      [inHat(q => { const b = both(q), s = q[0] > 0 ? 1 : 0.95; return (min(chain(b, [[0.15, 0.03, -0.02, 0.045], [0.26, 0.22, -0.03, 0.036], [0.42, 0.36, -0.02, 0.031], [0.50 * s, 0.56, 0.02, 0.02], [0.45 * s, 0.70, 0.05, 0.005]], 0.02), seg(b, [0.26, 0.22, -0.03], [0.20, 0.44, 0.06], 0.026, 0.005), seg(b, [0.40, 0.34, -0.02], [0.35, 0.56, 0.04], 0.025, 0.005), seg(b, [0.44, 0.40, -0.02], [0.60, 0.50, 0.03], 0.022, 0.004)) + at(q, 30, 4) * 0.008) * 0.85; }), { ...BONE, c: p => mix3([0.22, 0.14, 0.08], [0.56, 0.42, 0.27], clamp((p[1] - 2.45) * 1.1 + at(p, 14, 3))) }]] },
    tool: { ...LONG, surf: [
      heaped(X + 0.05, 0.19),
      [p => (chain(p, [[X + 0.05, -0.1, Z, 0.034], [X + 0.01, 0.7, Z, 0.032], [X + 0.05, 1.3, Z, 0.036], [X, 1.93, Z, 0.034], [X + 0.03, 2.2, Z, 0.044], [X - 0.13, 2.42, Z, 0.042], [X - 0.13, 2.66, Z, 0.034], [X + 0.02, 2.80, Z, 0.026], [X + 0.15, 2.73, Z, 0.012], [X + 0.17, 2.66, Z, 0.004]], 0.03) + at(p, 14, 4) * 0.03) * 0.8, wood([0.12, 0.075, 0.04], [0.36, 0.23, 0.12])],
      [p => chain(p, [[X + 0.05, 2.18, Z, 0.026], [X + 0.16, 2.34, Z, 0.022], [X + 0.17, 2.46, Z, 0.005]], 0.02), wood()],
      [p => { let d = 9; for (const l of [[X - 0.21, 2.52, 2.4], [X - 0.17, 2.74, 1.9], [X - 0.04, 2.86, 1.2], [X + 0.22, 2.44, 0.7], [X + 0.12, 2.24, -0.5], [X - 0.05, 2.24, 2.7]]) d = min(d, leaf(p, [l[0], l[1], Z + 0.03], l[2], 0.10, 0.045)); return d; }, GREEN],
      [p => sph(p, [X + 0.02, 2.55, Z], 0.075), lit([0.55, 1, 0.35], 1.3)]],
      glow: [[[X + 0.02, 2.55, Z], 0.28, [0.65, 1, 0.45], 0.65]] },
  };

  // A blindfold with a green light behind it and horns, a warglaive.
  const EYE_Y = 2.318;
  O.demonhunter = {
    hat: { ...HAT, y: 2.58, half: 0.66, fixed: true, surf: [
      [p => max(abs(smin(sph(p, TOP, 0.388), sph(both(p), [0.123, EYE_Y - 0.002, 0.355], 0.082), 0.05)) - 0.012 + 0.004 * sin(p[1] * 130 + p[0] * 14), abs(p[1] - EYE_Y - 0.03 * p[0]) - 0.074) * 0.7, cloth([0.07, 0.022, 0.085], 0.3)],
      [p => { const b = both(p), x = b[0] - 0.123, y = p[1] - EYE_Y - 0.03 * p[0] + 0.15 * (b[0] - 0.12) * -1; return max(abs(smin(sph(p, TOP, 0.388), sph(b, [0.123, EYE_Y - 0.002, 0.355], 0.082), 0.05)) - 0.018, hypot(x / 0.058, y / 0.026) - 1 > 0 ? (hypot(x / 0.058, y / 0.026) - 1) * 0.026 : -0.01, -p[2]) * 0.7; }, lit(FEL, 1.5)],
      [inHat(q => chain(both(q), [[0.20, 0.02, 0.06, 0.07], [0.33, 0.13, 0.04, 0.064], [0.47, 0.17, 0.0, 0.052], [0.57, 0.28, 0.02, 0.040], [0.57, 0.44, 0.07, 0.024], [0.49, 0.54, 0.12, 0.004]], 0.03) + sin(hypot(q[0], q[1]) * 95) * 0.0035), horn([0.05, 0.035, 0.05], [0.20, 0.13, 0.17])]],
      glow: [[[-0.12, 2.315, 0.4], 0.10, [0.5, 1, 0.3], 0.6], [[0.123, 2.32, 0.4], 0.10, [0.5, 1, 0.3], 0.6]] },
    tool: { ...HELD, y: 1.95, half: 0.50, surf: (() => {
      const blade = (p, w) => { const y = abs(p[1] - 1.95), k = clamp((y - 0.10) / 0.80), cx = X - 0.10 - 0.30 * sin(k * 1.9) * 0.55 + 0.34 * k * k, ww = w * (0.055 + 0.075 * sin(PI * clamp(k * 1.1 + 0.05)) * (1 - k * 0.55)) * smooth(1.0, 0.9, k); return [p[0] - cx, ww, y, k]; };
      return [[p => { const [x, w, y] = blade(p, 1); return max(abs(x) - w, abs(p[2] - Z) - 0.022 + 0.017 * clamp(abs(x) / max(w, 0.01)), 0.09 - y, y - 0.90) * 0.55; }, metal([0.075, 0.09, 0.09], 0.15)],
        [p => { const [x, w, y] = blade(p, 1); return max(abs(x + w * 0.72) - w * 0.16 - 0.004, abs(p[2] - Z) - 0.019, 0.14 - y, y - 0.80) * 0.5; }, lit(FEL, 1.5)],
        [p => min(chain([p[0], 1.95 + abs(p[1] - 1.95), p[2]], [[X, 1.95, Z, 0.030], [X, 2.05, Z, 0.034], [X - 0.09, 2.10, Z, 0.045]]), 9), metal([0.30, 0.18, 0.06], 0.2)], [p => grip(p, 1.86, 2.04, 0.036), LEATHER]];
    })(), glow: [[[X - 0.25, 2.35, Z], 0.2, [0.5, 1, 0.3], 0.35], [[X - 0.25, 1.55, Z], 0.2, [0.5, 1, 0.3], 0.35]] },
  };

  // A dragon's brow of scales, a staff with wings.
  const scales = { c: p => { const q = hatSpace(p), a = atan2(q[2] - HEAD[2], q[0] - HEAD[0]) * 7, v = q[1] * 19, i = floor(v), u = a + (i % 2) * 0.5, x = u - floor(u) - 0.5, y = v - i; return mix3([0.02, 0.11, 0.10], [0.08, 0.42, 0.34], clamp(1.15 - hypot(x * 1.7, 1 - y) + at(p, 9, 3) * 0.5)); }, spec: 0.5, tight: 24, dust: 0.45, bump: p => { const q = hatSpace(p), a = atan2(q[2] - HEAD[2], q[0] - HEAD[0]) * 7, v = q[1] * 19, i = floor(v), u = a + (i % 2) * 0.5, x = u - floor(u) - 0.5; return hypot(x * 1.7, 1 - v + i) * 0.010; } };
  O.evoker = {
    hat: { ...HAT, y: 2.70, half: 0.62, surf: [
      [inHat(q => { let d = helm(q, 0.405); const b = both(q); d = smin(d, ell(b, [0.13, 0.03, 0.29], [0.11, 0.035, 0.09]), 0.03); return d; }), scales],
      [inHat(q => { let d = 9; for (let i = 0; i < 4; i++) { const a = 0.95 - i * 0.42, c = [HEAD[0], HEAD[1] + 0.39 * sin(a + 0.35), HEAD[2] + 0.39 * cos(a + 0.35)]; d = min(d, seg(q, c, [c[0], c[1] + 0.16 - 0.015 * i, c[2] - 0.07], 0.045, 0.003)); } const b = both(q); for (let i = 0; i < 2; i++) d = min(d, seg(b, [0.38, -0.13 - i * 0.11, -0.02], [0.52 - i * 0.03, -0.09 - i * 0.12, -0.08], 0.04, 0.003)); return d; }), metal([0.50, 0.27, 0.06], 0.2)],
      [inHat(q => chain(both(q), [[0.21, 0.05, 0.08, 0.07], [0.30, 0.20, 0.02, 0.06], [0.36, 0.37, -0.06, 0.044], [0.45, 0.52, -0.12, 0.026], [0.54, 0.61, -0.14, 0.004]], 0.03) + sin(q[1] * 95) * 0.0035), horn([0.20, 0.14, 0.09], [0.55, 0.42, 0.28])],
      [inHat(q => ell(q, [-0.005, 0.045, 0.37], [0.034, 0.05, 0.026])), lit([1, 0.25, 0.12], 1.2)]],
      glow: [[[0.01, 2.53, 0.4], 0.10, [1, 0.45, 0.25], 0.45]] },
    tool: { ...LONG, surf: [
      heaped(X + 0.05, 0.19),
      [p => staff(p, 2.36, 0.026), wood([0.07, 0.05, 0.045], [0.20, 0.13, 0.10])],
      [p => { const b = [abs(p[0] - X), p[1] - 2.36, p[2] - Z]; let d = chain(b, [[0.02, -0.02, 0, 0.034], [0.15, 0.08, 0, 0.026], [0.25, 0.30, 0, 0.018], [0.27, 0.46, 0, 0.003]], 0.015); d = min(d, seg(b, [0.15, 0.08, 0], [0.33, 0.20, 0], 0.016, 0.003), seg(b, [0.1, 0.03, 0], [0.30, 0.04, 0], 0.016, 0.003), max(hypot(b[0], b[2]) - 0.042, abs(b[1] + 0.04) - 0.05)); return d; }, metal([0.50, 0.27, 0.06], 0.2)],
      [p => { const b = [abs(p[0] - X), p[1] - 2.36, p[2] - Z], x = b[0], y = b[1]; const t = atan2(y - 0.02, x - 0.05), r = hypot(x - 0.05, y - 0.02), edge = 0.20 + 0.20 * smooth(0.3, 1.1, t) - 0.055 * abs(sin(t * 5.2)); return max(r - edge, 0.02 - t, t - 1.12, 0.05 - r, abs(b[2]) - 0.006) * 0.5; }, { c: () => [0.05, 0.27, 0.22], spec: 0.2, tight: 12, soft: 0.3, dust: 0.2 }],
      [p => ell(p, [X, 2.56, Z], [0.10, 0.135, 0.10]), lit([1, 0.28, 0.10], 1.1)]],
      glow: [[[X, 2.56, Z], 0.30, [1, 0.5, 0.25], 0.6]] },
  };
  return O;
};
