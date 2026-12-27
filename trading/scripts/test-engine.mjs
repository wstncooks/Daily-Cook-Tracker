// Checks the engine for hidden bias. Run: node trading/scripts/test-engine.mjs
import '../engine.js';
import assert from 'node:assert';
const { Engine: E } = globalThis;
let s = 12345; const rnd = () => { s |= 0; s = s + 0x6D2B79F5 | 0; let t = Math.imul(s ^ s >>> 15, 1 | s); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; };
// A pure random walk: no strategy can have an edge here, so gross results must be about zero.
function walk(days) {
  const out = []; let p = 100; const t0 = Date.UTC(2021, 0, 4);
  for (let d = 0; d < days; d++) { const wd = new Date(t0 + d * 864e5).getUTCDay(); if (wd === 0 || wd === 6) continue;
    for (let m = 13 * 60; m < 21 * 60; m += 5) { const o = p; let h = p, l = p; for (let k = 0; k < 60; k++) { p *= 1 + (rnd() < .5 ? 1 : -1) * 0.00025; if (p > h) h = p; if (p < l) l = p; } out.push({ t: t0 + d * 864e5 + m * 6e4, o, h, l, c: p, v: 1 }); } }
  return out;
}
const bars = walk(4500), ctx = E.prepare(bars);
for (const id in E.S) { const r = E.stats(E.run(ctx, id, { rr: 2, cost: 0 })); console.log(`random walk ${id.padEnd(6)} n${r.n} avg ${r.avg.toFixed(3)}R t ${r.t.toFixed(1)}`); assert(r.t < 3, id + ' profits on noise: engine is biased'); }
// No look-ahead: cutting off the future must not change trades already closed.
const cutI = Math.floor(bars.length * .1), part = E.prepare(bars.slice(0, cutI)), full = E.prepare(bars.slice(0, cutI * 2)), end = part.b[part.days.at(-1).s].t;
for (const id in E.S) { const a = E.run(part, id).filter(x => x.x < end), b = E.run(full, id).filter(x => x.x < end); assert(a.length > 5); assert.deepEqual(a, b, id); }
// Costs only ever hurt; New York time follows daylight saving.
for (const id in E.S) assert(E.stats(E.run(part, id, { cost: .001 })).avg < E.stats(E.run(part, id, { cost: 0 })).avg);
assert.equal(E.nyOffset(Date.UTC(2026, 2, 8, 6, 59)), -5); assert.equal(E.nyOffset(Date.UTC(2026, 2, 8, 7)), -4); assert.equal(E.nyOffset(Date.UTC(2026, 10, 1, 6)), -5);
assert.equal(E.parseCSV('time,open,high,low,close,Volume\n1700000000,1,2,0.5,1.5,9')[0].t, 17e11);
console.log('all checks passed');
