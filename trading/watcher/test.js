const assert = require('assert'), B = require('./brain.js');
const at = (h, m, day = 15) => Date.UTC(2026, 11, day, h + 5, m, 5); // New York winter time; Dec 15 is a Tuesday
const o = { readable: true, market: 'BTCUSD', timeframeMinutes: 5, price: 101, rangeHigh: 100.8, rangeLow: 99.2, lastClosedCandle: 'above_range', earlierBreakout: 'no', see: '', lesson: '', marks: [] };
const v = (x, h, m, d) => B.verdict({ ...o, ...x }, at(h, m, d));
assert.equal(v({}, 10, 30).ticket, 'BUY BTCUSD entry 101 stop 100 target 104 setup Opening range breakout');
assert.equal(v({ price: 99, lastClosedCandle: 'below_range' }, 10, 30).ticket, 'SELL BTCUSD entry 99 stop 100 target 96 setup Opening range breakout');
// Nothing else may ever produce a ticket.
for (const [x, h, m, d] of [[{}, 9, 45], [{}, 10, 0], [{}, 12, 6], [{}, 17, 0], [{}, 10, 30, 19], [{ readable: false }, 10, 30], [{ timeframeMinutes: 1 }, 10, 30], [{ timeframeMinutes: null }, 10, 30], [{ rangeHigh: null }, 10, 30], [{ rangeHigh: 90 }, 10, 30], [{ earlierBreakout: 'yes' }, 10, 30], [{ earlierBreakout: 'unclear' }, 10, 30], [{ lastClosedCandle: 'unclear' }, 10, 30], [{ lastClosedCandle: 'inside_range' }, 10, 30], [{ price: 100 }, 10, 30], [{ price: null }, 10, 30], [{ price: 105 }, 10, 30], [{ price: 100.05, rangeHigh: 100.04, rangeLow: 99.96 }, 10, 30]]) { const r = v(x, h, m, d); assert(!r.ticket && r.tone === 'wait' && r.act, JSON.stringify([x, h, m, r])); }
assert(v({}, 10, 5).ticket && v({}, 12, 0).ticket, 'first and last allowed candles');
assert(B.shouldLook(at(9, 35)) && !B.shouldLook(at(9, 30)) && !B.shouldLook(at(12, 5)) && B.shouldLook(at(12, 5), true) && !B.shouldLook(at(10, 0, 20), true));
const [w, h] = B.fitSize(3840, 2160); assert(Math.ceil(w / 28) * Math.ceil(h / 28) <= 4784 && w > 2000); assert.deepEqual(B.fitSize(1920, 1080, 1568, 1568), [1456, 819]); assert.deepEqual(B.fitSize(1075, 1520, 1568, 1568), [924, 1307]);
// The practice chart must take exactly the trades the backtest takes.
require('./plan.js');
const { Engine: E, Plan: P } = globalThis; let seed = 7; const rnd = () => (seed = (Math.imul(seed, 1103515245) + 12345) >>> 0) / 2 ** 32;
const bars = []; let p = 100; for (let t = Date.UTC(2026, 1, 2), i = 0; i < 288 * 90; i++, t += P.M5) { const k = p; let hi = p, lo = p; for (let j = 0; j < 20; j++) { p *= 1 + (rnd() - 0.5) * 0.0012; hi = Math.max(hi, p); lo = Math.min(lo, p); } bars.push({ t, o: k, h: hi, l: lo, c: p, v: 1 }); }
const want = E.run(E.prepare(bars), 'orb', { rr: 3, cost: 0.0002 }).slice(5); assert(want.length > 30);
for (const a of want) { const d = P.ny(a.t).day, z = P.read(bars.filter(x => x.t >= P.at(d - 5, 570) && x.t < P.at(d, 960)), { now: P.at(d, 960) }).plan.done; assert(z && z.t === a.t && z.dir === a.dir && z.why === a.why && Math.abs(z.R - a.R) < 0.02, new Date(a.t).toISOString()); }
const n0 = P.at(P.ny(want[0].t).day, 700); assert.equal(P.read(bars.filter(x => x.t < n0 && x.t !== n0 - 9 * P.M5), { now: n0 }).title, 'Prices are missing');
console.log('plan rules passed');
