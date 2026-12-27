// Backtest engine shared by the homebase page and scripts/backtest.mjs.
// Rules: signals use closed bars only; market entries fill at the next bar's open;
// if one bar touches both stop and target the stop wins; everything is flat by the session close.
(function (root) {
  // New York is UTC-4 from the 2nd Sunday of March to the 1st Sunday of November, else UTC-5.
  const dst = {};
  function nyOffset(ms) {
    const y = new Date(ms).getUTCFullYear();
    if (!dst[y]) {
      const sun = (m, n) => { const d = new Date(Date.UTC(y, m, 1)).getUTCDay(); return 1 + ((7 - d) % 7) + (n - 1) * 7; };
      dst[y] = [Date.UTC(y, 2, sun(2, 2), 7), Date.UTC(y, 10, sun(10, 1), 6)];
    }
    return ms >= dst[y][0] && ms < dst[y][1] ? -4 : -5;
  }

  // bars: [{t(ms), o, h, l, c, v}] sorted. Keeps New York 09:30-16:00 on weekdays.
  function prepare(bars, open = 570, close = 960) {
    const b = [];
    for (const x of bars) {
      const ny = new Date(x.t + nyOffset(x.t) * 36e5), dow = ny.getUTCDay();
      const min = ny.getUTCHours() * 60 + ny.getUTCMinutes();
      if (dow === 0 || dow === 6 || min < open || min >= close) continue;
      b.push({ ...x, min, day: Math.floor(ny.getTime() / 864e5) });
    }
    let atr = 0, ema = 0, pv = 0, vv = 0, ds = 0, dh = 0, dl = 0, pdh = null, pdl = null, dayNo = -1;
    const days = [];
    for (let i = 0; i < b.length; i++) {
      const x = b[i], p = b[i - 1];
      if (!p || p.day !== x.day) {
        if (p) { pdh = dh; pdl = dl; days[dayNo].e = i - 1; }
        dayNo++; ds = i; dh = x.h; dl = x.l; pv = vv = 0;
        days.push({ s: i, e: i });
      }
      dh = Math.max(dh, x.h); dl = Math.min(dl, x.l);
      // The true range skips the overnight gap so it measures intraday movement.
      const tr = i > ds ? Math.max(x.h, p.c) - Math.min(x.l, p.c) : x.h - x.l;
      atr = i ? atr + (tr - atr) / 20 : tr;
      ema = i ? ema + (x.c - ema) * 2 / 51 : x.c;
      const w = x.v || 1; pv += w * (x.h + x.l + x.c) / 3; vv += w;
      Object.assign(x, { i, atr, ema, vwap: pv / vv, ds, dn: dayNo, pdh, pdl });
    }
    if (days.length) days[dayNo].e = b.length - 1;
    const step = b.length > 1 ? Math.min(...b.slice(1, 200).map((x, i) => x.t - b[i].t).filter(d => d > 0)) / 6e4 : 5;
    return { b, days, step };
  }

  const near = (x, m) => Math.abs(x.c - x.o) > m * x.atr;

  // Each strategy returns an order, or null, given the closed bar i.
  const S = {
    orb: { name: 'Opening range breakout', perDay: 1, rr: [1.5, 2, 3],
      sig({ b, step }, i, st) {
        const x = b[i], n = Math.round(30 / step), k = i - x.ds;
        if (k < n || x.min >= 720) return null;
        if (st.day !== x.dn) { st.day = x.dn; st.h = -1e99; st.l = 1e99; for (let j = x.ds; j < x.ds + n; j++) { st.h = Math.max(st.h, b[j].h); st.l = Math.min(st.l, b[j].l); } }
        if (x.c > st.h) return { dir: 1, stop: (st.h + st.l) / 2 };
        if (x.c < st.l) return { dir: -1, stop: (st.h + st.l) / 2 };
        return null;
      } },
    mom: { name: 'Intraday momentum', perDay: 3, rr: [99],
      // Trade only when price leaves the usual range for this time of day; trail with VWAP.
      sig({ b, days, step }, i) {
        const x = b[i], k = i - x.ds;
        if (x.dn < 15 || (x.min + step) % 30 !== 0 || k < 5 || x.min >= 900) return null;
        let s = 0, n = 0;
        for (let d = x.dn - 14; d < x.dn; d++) { const q = days[d].s + k; if (q <= days[d].e) { s += Math.abs(b[q].c / b[days[d].s].o - 1); n++; } }
        if (n < 10) return null;
        const o = b[x.ds].o, sg = s / n;
        if (x.c > o * (1 + sg) && x.c > x.vwap) return { dir: 1, stop: Math.min(x.vwap, x.c - x.atr), trail: 1 };
        if (x.c < o * (1 - sg) && x.c < x.vwap) return { dir: -1, stop: Math.max(x.vwap, x.c + x.atr), trail: 1 };
        return null;
      } },
    fvg: { name: 'Fair value gap retest', perDay: 3, rr: [1.5, 2, 3],
      sig({ b }, i) {
        const x = b[i], a = b[i - 2]; if (!a || i - 2 < x.ds || x.min >= 900) return null;
        if (x.l - a.h > 0.3 * x.atr) return { dir: 1, limit: x.l, stop: a.l, ttl: 24 };
        if (a.l - x.h > 0.3 * x.atr) return { dir: -1, limit: x.h, stop: a.h, ttl: 24 };
        return null;
      } },
    fvgt: { name: 'Fair value gap with trend', perDay: 3, rr: [1.5, 2, 3],
      sig(c, i, st) {
        const o = S.fvg.sig(c, i, st), x = c.b[i], p = c.b[i - 10];
        if (!o || !p) return null;
        return o.dir * (x.c - x.vwap) > 0 && o.dir * (x.ema - p.ema) > 0 ? o : null;
      } },
    vwap: { name: 'VWAP pullback', perDay: 2, rr: [1.5, 2, 3],
      sig({ b }, i) {
        const x = b[i], p = b[i - 10]; if (!p || i - x.ds < 12 || x.min >= 900 || !near(x, 0.3)) return null;
        const up = x.ema > p.ema && x.c > x.ema, dn = x.ema < p.ema && x.c < x.ema;
        if (up && x.l <= x.vwap && x.c > x.vwap && x.c > x.o) return { dir: 1, stop: x.l - 0.5 * x.atr };
        if (dn && x.h >= x.vwap && x.c < x.vwap && x.c < x.o) return { dir: -1, stop: x.h + 0.5 * x.atr };
        return null;
      } },
    sweep: { name: 'Liquidity sweep reversal', perDay: 2, rr: [1.5, 2, 3],
      sig({ b }, i) {
        const x = b[i]; if (x.pdh == null || i - x.ds < 1 || x.min >= 900) return null;
        if (x.l < x.pdl && x.c > x.pdl) return { dir: 1, stop: x.l - 0.25 * x.atr };
        if (x.h > x.pdh && x.c < x.pdh) return { dir: -1, stop: x.h + 0.25 * x.atr };
        return null;
      } },
    rand: { name: 'Coin flip (control)', perDay: 2, rr: [2],
      sig({ b }, i, st) {
        st.r = (Math.imul(st.r || 7, 1103515245) + 12345) >>> 0;
        const x = b[i]; if (x.min >= 900 || (st.r >>> 8) % 25) return null;
        const d = (st.r >>> 20) & 1 ? 1 : -1; return { dir: d, stop: x.c - d * 1.5 * x.atr };
      } },
  };

  // cost: fee + slippage per side, as a fraction of price (0.0002 = 0.02%).
  function run(ctx, id, { rr = 2, cost = 0.0002, dir = 0 } = {}) {
    const { b, days } = ctx, s = S[id], st = {}, out = [];
    let pend = null, pos = null, day = -1, n = 0;
    const shut = (i, px, why) => {
      const g = pos.dir * (px - pos.e) / pos.r, fee = cost * (px + pos.e) / pos.r;
      out.push({ t: b[pos.i].t, x: b[i].t, dir: pos.dir, e: pos.e, stop: pos.s0, px, g, R: g - fee, why }); pos = null;
    };
    for (let i = 0; i < b.length; i++) {
      const x = b[i], last = i === days[x.dn].e;
      if (x.dn !== day) { day = x.dn; n = 0; pend = null; }
      let fresh = false;
      if (pend && !pos) {
        let e = null;
        if (pend.limit == null) e = x.o;
        else if (pend.dir * (pend.limit - (pend.dir > 0 ? x.l : x.h)) > 0) e = pend.dir > 0 ? Math.min(pend.limit, x.o) : Math.max(pend.limit, x.o);
        if (e != null) {
          let r = pend.dir * (e - pend.stop); const min = Math.max(0.5 * x.atr, e * 0.0005);
          if (r > 0) { if (r < min) r = min; const sp = e - pend.dir * r; pos = { dir: pend.dir, e, r, s: sp, s0: sp, tp: e + pend.dir * r * rr, i, trail: pend.trail }; n++; fresh = pend.limit != null; }
          pend = null;
        } else if (i >= pend.till) pend = null;
      }
      if (pos) {
        const lo = pos.dir > 0 ? x.l : x.h, hi = pos.dir > 0 ? x.h : x.l;
        if (pos.dir * (lo - pos.s) <= 0) shut(i, pos.i !== i && pos.dir * (x.o - pos.s) < 0 ? x.o : pos.s, 'stop');
        else if (!fresh && pos.dir * (hi - pos.tp) >= 0) shut(i, pos.tp, 'target');
        else if (last) shut(i, x.c, 'close');
        else if (pos.trail) pos.s = pos.dir > 0 ? Math.max(pos.s, Math.min(x.vwap, x.c)) : Math.min(pos.s, Math.max(x.vwap, x.c));
      }
      if (!last) {
        const o = s.sig(ctx, i, st);
        if (o && !pos && n < s.perDay && (!dir || o.dir === dir)) pend = { ...o, till: i + (o.ttl || 1) };
      }
    }
    return out;
  }

  function stats(tr) {
    const n = tr.length; if (!n) return { n: 0, win: 0, avg: 0, gross: 0, tot: 0, pf: 0, dd: 0, t: 0 };
    let s = 0, g = 0, w = 0, up = 0, dn = 0, pk = 0, dd = 0;
    for (const x of tr) { s += x.R; g += x.g; if (x.R > 0) { w++; up += x.R; } else dn -= x.R; pk = Math.max(pk, s); dd = Math.max(dd, pk - s); }
    const m = s / n, sd = Math.sqrt(tr.reduce((a, x) => a + (x.R - m) ** 2, 0) / Math.max(1, n - 1));
    return { n, win: w / n, avg: m, gross: g / n, tot: s, pf: dn ? up / dn : Infinity, dd, t: sd ? m / sd * Math.sqrt(n) : 0 };
  }

  // Pick the target on the first part of the data, then judge it on the part it never saw.
  function evaluate(ctx, id, { cost, split = 0.6 } = {}) {
    const cut = ctx.b[Math.floor(ctx.b.length * split)].t; let best = null;
    for (const rr of S[id].rr) {
      const tr = run(ctx, id, { rr, cost }), a = tr.filter(x => x.t < cut), z = tr.filter(x => x.t >= cut), r = { rr, cut, tr, train: stats(a), test: stats(z) };
      if (!best || r.train.avg > best.train.avg) best = r;
    }
    const { train: a, test: z } = best;
    best.verdict = z.n < 50 || a.n < 50 ? 'Too few trades' : a.avg > 0 && z.avg > 0 && z.t >= 2 ? 'Passed' : a.avg > 0 && z.avg > 0 ? 'Unproven' : 'Failed';
    return best;
  }

  function parseCSV(text) {
    const L = text.trim().split(/\r?\n/), H = L[0].split(',').map(s => s.trim().toLowerCase().replace(/"/g, ''));
    const at = (...k) => H.findIndex(h => k.includes(h)), I = [at('time', 'open_time', 'date', 'datetime', 'timestamp'), at('open'), at('high'), at('low'), at('close'), at('volume')];
    if (I.slice(0, 5).some(x => x < 0)) throw Error('Needs time, open, high, low and close columns.');
    const out = [];
    for (let k = 1; k < L.length; k++) {
      const p = L[k].split(',').map(s => s.replace(/"/g, '')), r = p[I[0]], num = +r;
      const t = Number.isFinite(num) ? (num < 1e11 ? num * 1000 : num) : Date.parse(r), x = { t, o: +p[I[1]], h: +p[I[2]], l: +p[I[3]], c: +p[I[4]], v: I[5] < 0 ? 0 : +p[I[5]] || 0 };
      if ([x.t, x.o, x.h, x.l, x.c].every(Number.isFinite) && x.c > 0) out.push(x);
    }
    return out.sort((a, b) => a.t - b.t);
  }

  root.Engine = { prepare, run, stats, evaluate, parseCSV, S, nyOffset };
})(typeof globalThis !== 'undefined' ? globalThis : this);
