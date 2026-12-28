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
console.log('plan rules passed');
