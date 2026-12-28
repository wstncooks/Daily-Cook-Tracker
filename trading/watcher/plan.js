// Turns 5-minute candles into coaching. Entries come from the backtested rule in ../engine.js (S.orb), not a copy of it.
(function (root) {
  const E = root.Engine, M5 = 3e5, RR = 3;
  const ny = ms => { const d = new Date(ms + E.nyOffset(ms) * 36e5), w = d.getUTCDay(); return { min: d.getUTCHours() * 60 + d.getUTCMinutes(), weekday: w > 0 && w < 6, day: Math.floor(d.getTime() / 864e5) }; };
  // The moment it was `min` minutes past midnight in New York on day number `day`.
  const at = (day, min) => { const u = day * 864e5 + min * 6e4; return u - E.nyOffset(u + 5 * 36e5) * 36e5; };
  const fmt = x => x.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: x >= 10 ? 2 : 5 });

  // One day, candle by candle, with the same fills as Engine.run. `order` replaces the plan's signal with the user's own call.
  function walk(ctx, d, cost, order) {
    const { b } = ctx, st = {}; let pend = null, pos = null, done = null;
    const n = 6, hi = Math.max(...b.slice(d.s, d.s + n).map(x => x.h)), lo = Math.min(...b.slice(d.s, d.s + n).map(x => x.l)), mid = (hi + lo) / 2;
    const size = (o, e, x) => {
      let r = o.dir * (e - o.stop); if (r <= 0) { if (!order) return null; r = (hi - lo) / 2; }
      r = Math.max(r, 0.5 * x.atr, e * 0.0005);
      return { dir: o.dir, e, r, stop: e - o.dir * r, tp: e + o.dir * r * RR, costR: 2 * cost * e / r, sig: o.sig };
    };
    for (let i = d.s; i <= d.e; i++) {
      const x = b[i], last = x.min >= 955;
      if (pend && !pos && !done) { const p = size(pend, x.o, x); if (p) pos = { ...p, t: x.t }; pend = null; }
      if (pos) {
        const a = pos.dir > 0 ? x.l : x.h, z = pos.dir > 0 ? x.h : x.l; let px = null, why;
        if (pos.dir * (a - pos.stop) <= 0) { px = pos.t !== x.t && pos.dir * (x.o - pos.stop) < 0 ? x.o : pos.stop; why = 'stop'; }
        else if (pos.dir * (z - pos.tp) >= 0) { px = pos.tp; why = 'target'; } else if (last) { px = x.c; why = 'close'; }
        if (px != null) { done = { ...pos, px, x: x.t, why, R: pos.dir * (px - pos.e) / pos.r - cost * (px + pos.e) / pos.r }; pos = null; }
      }
      if (!last && !pos && !done) { const o = order ? (order.t === x.t ? { dir: order.dir, stop: mid } : null) : E.S.orb.sig(ctx, i, st); if (o) pend = { ...o, sig: x.t }; }
    }
    const x = b[d.e];
    return { pend: pend && size(pend, x.c, x), pos, done, now: pos ? pos.dir * (x.c - pos.e) / pos.r : 0 };
  }

  // Fair value gaps still open, the same way the TradingView overlay draws them. Context only.
  function gaps(b, d) {
    let g = [];
    for (let i = d.s; i <= d.e; i++) {
      const x = b[i], a = b[i - 2]; g = g.filter(q => q.dir > 0 ? x.l > q.lo : x.h < q.hi);
      if (!a || i - 2 < d.s) continue;
      if (x.l - a.h > 0.3 * x.atr) g.push({ dir: 1, lo: a.h, hi: x.l, t: a.t });
      else if (a.l - x.h > 0.3 * x.atr) g.push({ dir: -1, lo: x.h, hi: a.l, t: a.t });
    }
    return g.slice(-4);
  }

  // bars: closed candles only, [{t,o,h,l,c,v}]. now: the time to coach for.
  function read(bars, { now, cost = 0.0002, order = null } = {}) {
    const t = ny(now), v = { tone: 'wait', gaps: [], range: null, plan: null, mine: null, signal: null };
    const say = (title, act, why, lesson) => Object.assign(v, { title, act, why, lesson });
    if (!t.weekday || t.min < 570) return say(t.weekday ? 'Market opens at 9:30' : 'Weekend, no trades', 'Wait for the New York session.', 'The plan was only tested from 9:30 to 4:00 New York time on weekdays.', 'Fewer, better trades beat trading all day.');
    const ctx = E.prepare(bars), d = ctx.days[ctx.days.length - 1], b = ctx.b, x = b[b.length - 1];
    if (t.min < 575) return say('Range is building', 'Hands off until 10:00.', 'The first 30 minutes set the high and low you will trade from.', 'The open is fast and messy. Let other people fight over it.');
    const whole = d && x.day === t.day && b[d.s].min === 570 && x.t - b[d.s].t === (d.e - d.s) * M5;
    if (!whole || now - x.t >= 2 * M5 && t.min < 960) return say('Prices are missing', 'No trades until the feed catches up.', 'Some of today\'s candles have not arrived, so any signal could be wrong.', 'If you can\'t trust your data, you can\'t trust the trade.');
    v.gaps = gaps(b, d); v.trend = x.c >= x.vwap ? 'Above VWAP: buyers lead today' : 'Below VWAP: sellers lead today';
    if (d.e - d.s < 5) return say('Range is building', 'Hands off until 10:00.', 'The first 30 minutes set the high and low you will trade from.', 'The open is fast and messy. Let other people fight over it.');
    const r = b.slice(d.s, d.s + 6), hi = Math.max(...r.map(q => q.h)), lo = Math.min(...r.map(q => q.l));
    v.range = { hi, lo, t: r[0].t }; v.plan = walk(ctx, d, cost, null); if (order) v.mine = walk(ctx, d, cost, order);
    const { pend, pos, done } = v.plan, k = pend || pos || done;
    v.skip = !!k && k.costR > 0.15;
    if (k && v.skip && !(done && t.min >= 960)) return say('Skip this one', 'Costs are too high for this small range.', `Fees and spread would eat ${k.costR.toFixed(2)}R of the trade. The limit is 0.15R.`, 'A small range means a tight stop, so the same fee takes a bigger bite.');
    if (pend) {
      const up = pend.dir > 0; v.tone = up ? 'buy' : 'sell'; v.signal = pend;
      return say(up ? 'Buy setup' : 'Sell setup', `Entry near ${fmt(pend.e)}, stop ${fmt(pend.stop)}, target ${fmt(pend.tp)}.`,
        `A candle closed ${up ? 'above the range high' : 'below the range low'}. That is the plan's one trade today.`, 'Your stop goes at the middle of the range. If price gets back there, the breakout failed.');
    }
    if (pos) return say('Trade is open', 'If you\'re in, leave the stop and target alone. If not, don\'t chase it.', `The plan ${pos.dir > 0 ? 'bought' : 'sold'} at ${fmt(pos.e)}, stop ${fmt(pos.stop)}, target ${fmt(pos.tp)}. It is at ${v.plan.now >= 0 ? '+' : ''}${v.plan.now.toFixed(1)}R.`, 'Most breakouts fail. The plan needs its few big winners, so don\'t cut them early.');
    if (done) return say('Done for today', 'One trade a day. Write it in your journal.', `The plan's trade ended at ${done.R >= 0 ? '+' : ''}${done.R.toFixed(2)}R (${{ stop: 'hit the stop', target: 'hit the target', close: 'closed at 4:00' }[done.why]}).`, 'Judge yourself on following the plan. One result tells you almost nothing.');
    if (t.min > 720) return say('No trade today', 'Sit out until tomorrow.', 'No candle closed outside the range before noon.', 'Sitting out is part of the plan. It costs nothing.');
    const w = x.h > hi || x.l < lo;
    return say('Wait', `Buy only on a close above ${fmt(hi)}. Sell only on a close below ${fmt(lo)}.`, w ? 'Price poked outside the range but closed back inside.' : 'Price is still inside the opening range.', w ? 'That poke is a wick. It can be a sweep: price grabs stops, then turns around.' : 'Only the close counts. A candle can look like a breakout until its last second.');
  }
  root.Plan = { read, walk, ny, at, fmt, M5 };
})(typeof globalThis !== 'undefined' ? globalThis : this);
