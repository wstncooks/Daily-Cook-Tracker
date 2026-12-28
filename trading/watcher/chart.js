'use strict';
const $ = i => document.getElementById(i), { read, ny, at, fmt, M5 } = Plan, V = window.Vela, feed = new V.CoinbaseProvider();
const store = (k, v) => { try { if (v === undefined) return JSON.parse(localStorage.getItem(k)); localStorage.setItem(k, JSON.stringify(v)); } catch { return null; } };
const S = { mode: 'practice', mk: 'BTC-USD', cost: 0.02, hide: false, ...store('coach.set') };
let score = store('coach.score') || [], chart = null, bars = [], order = null, day = 0, cur = 0, run = 0, ids = [], drawn = '', timer = 0, rang = 0, ticket = '';
S.mode = 'practice';
const keep = () => store('coach.set', { mk: S.mk, cost: S.cost, hide: S.hide });
const mine = x => ({ t: x.time, o: x.open, h: x.high, l: x.low, c: x.close, v: x.volume || 0 });
const theirs = x => ({ time: x.t, open: x.o, high: x.h, low: x.l, close: x.c, volume: x.v });
const R = x => (x >= 0 ? '+' : '') + x.toFixed(2) + 'R';
const load = m => { $('load').hidden = !m; $('load').textContent = m || ''; };

// Prices come through the feed directly, so signals only ever use candles the exchange has finished.
async function fetchBars(from, to) { return (await feed.getBars(S.mk, '5', { from, to })).map(mine).filter(x => x.t >= from && x.t < to); }

function build(opt) {
  stopPlay(); chart?.destroy(); ids = []; drawn = '';
  const dark = matchMedia('(prefers-color-scheme: dark)').matches;
  chart = new V.Vela('#chart', { timeframe: '5', theme: dark ? 'dark' : 'light', drawings: false, volume: false, ...opt });
  chart.renderer.set('timezone', 'America/New_York');
  return chart;
}

function draw(v, quiz) {
  const d = chart.drawings, L = [], end = at(day, 960), r = v.range;
  if (r) for (const [p, c, t] of [[r.hi, '#00a862', 'Range high'], [r.lo, '#d6336c', 'Range low']])
    L.push(['trendline', { anchors: [{ time: r.t, price: p }, { time: r.t + 6 * M5, price: p }], style: { lineColor: c, lineWidth: 2, extendRight: true }, text: { value: t, size: 'small', hAlign: 'left', vAlign: 'top' } }]);
  for (const g of v.gaps) L.push(['box', { anchors: [{ time: g.t, price: g.hi }, { time: Math.min(cur, end - M5), price: g.lo }], style: { lineColor: g.dir > 0 ? '#00a862' : '#d6336c', lineWidth: 1, fillColor: g.dir > 0 ? 'rgba(0,168,98,.16)' : 'rgba(214,51,108,.16)' } }]);
  const w = v.mine || (quiz || v.skip ? null : v.plan), k = w && (w.pos || w.done);
  if (k) { const a = k.t, z = Math.max(k.x || cur - M5, a + M5); // red is the risk, green is the reward
    L.push(['box', { anchors: [{ time: a, price: k.e }, { time: z, price: k.stop }], style: { lineColor: '#d6336c', lineWidth: 1, fillColor: 'rgba(214,51,108,.28)' } }],
      ['box', { anchors: [{ time: a, price: k.tp }, { time: z, price: k.e }], style: { lineColor: '#00a862', lineWidth: 1, fillColor: 'rgba(0,168,98,.22)' } }]); }
  const key = JSON.stringify(L); if (key === drawn) return; drawn = key;
  d.removeMany(ids); ids = [];
  for (const [t, o] of L) { const x = d.add(t, o); if (x) { ids.push(x.id); d.lock(x.id); } }
}

const mineText = m => !m ? 'No trade yet.' : m.done ? `${m.done.dir > 0 ? 'Bought' : 'Sold'} at ${fmt(m.done.e)}. Result ${R(m.done.R)} after costs.` : m.pos ? `${m.pos.dir > 0 ? 'Bought' : 'Sold'} at ${fmt(m.pos.e)}, now ${R(m.now)}. Stop ${fmt(m.pos.stop)}, target ${fmt(m.pos.tp)}.` : 'Order in. It fills at the next candle\'s open.';
const planTrade = v => v.plan && !v.skip ? v.plan.done : null;

function show() {
  const p = S.mode === 'practice', v = read(bars.filter(x => x.t < cur), { now: cur, cost: S.cost / 100, order: p ? order : null });
  const over = p && cur >= at(day, 960), quiz = p && S.hide && !order && !over && !!v.range;
  let { title, act, why, lesson, tone } = v;
  if (quiz) { tone = 'wait'; title = 'Your call'; act = 'Buy, sell or go to the next candle?'; why = 'The answer shows after you decide, or when the day ends.'; lesson = 'Ask: did this candle close outside the range, and is it before noon?'; }
  if (over) {
    const a = planTrade(v), m = v.mine && v.mine.done, ok = a ? !!m && m.dir === a.dir && m.sig === a.sig : !m;
    title = ok ? 'You followed the plan' : 'Off plan today'; act = `You: ${m ? R(m.R) : 'no trade'}. The plan: ${a ? R(a.R) : 'no trade'}.`;
    why = a ? `The plan ${a.dir > 0 ? 'bought' : 'sold'} at ${fmt(a.e)} after the ${clock(a.sig + M5)} close, and it ${{ stop: 'hit the stop', target: 'hit the target', close: 'closed at 4:00' }[a.why]}.` : v.skip ? 'There was a breakout, but costs were too high for such a small range.' : 'No candle closed outside the range before noon.';
    lesson = ok ? 'Good. A losing day that follows the plan is still a good day.' : m && m.R > 0 ? 'An off-plan win is luck. It teaches habits that cost you later.' : 'Replay this day and find the candle where the plan acted.';
    const id = S.mk + day; if (!score.some(q => q.id === id)) { score.push({ id, ok, me: m ? m.R : null, plan: a ? a.R : null }); store('coach.score', score); }
  }
  $('v').className = tone; $('t').textContent = title; $('a').textContent = act; $('why').textContent = why; $('les').textContent = lesson;
  $('trd').hidden = !v.trend; $('tr').textContent = v.trend || '';
  $('when').textContent = clock(cur) + ' New York, ' + new Date(cur).toLocaleDateString('en-US', { timeZone: 'America/New_York', weekday: 'long', month: 'long', day: 'numeric', year: 'numeric' });
  ticket = !p && v.signal ? `${v.signal.dir > 0 ? 'BUY' : 'SELL'} ${S.mk.replace('-', '')} entry ${+v.signal.e.toFixed(2)} stop ${+v.signal.stop.toFixed(2)} target ${+v.signal.tp.toFixed(2)} setup Opening range breakout` : '';
  $('cp').hidden = !ticket;
  $('prac').hidden = $('yd').hidden = $('sc').hidden = !p; $('you').textContent = mineText(v.mine);
  $('buy').disabled = $('sell').disabled = !!order || !v.range || cur >= at(day, 955); $('next').disabled = $('play').disabled = $('fin').disabled = over; if (over) stopPlay();
  const fin = score.length, sum = k => R(score.reduce((s, q) => s + (q[k] || 0), 0));
  $('s1').textContent = fin; $('s2').textContent = fin ? Math.round(100 * score.filter(q => q.ok).length / fin) + '%' : 'None yet'; $('s3').textContent = sum('me'); $('s4').textContent = sum('plan');
  if (chart) draw(v, quiz);
  if (ticket && rang !== v.signal.sig) { rang = v.signal.sig; beep(); }
}
const clock = ms => new Date(ms).toLocaleTimeString('en-US', { timeZone: 'America/New_York', hour: 'numeric', minute: '2-digit' });
function beep() { try { const c = new AudioContext(), o = c.createOscillator(), g = c.createGain(); g.gain.value = .15; o.frequency.value = 740; o.connect(g).connect(c.destination); o.start(); o.stop(c.currentTime + .35); o.onended = () => c.close(); } catch {} }

// Practice: a random past weekday, starting right after the opening range is set.
async function practice() {
  const me = ++run; clearTimeout(timer); stopPlay(); load('Finding a day to practice'); lockPrac(true);
  const today = ny(Date.now()).day; order = null;
  for (let k = 0; k < 4; k++) {
    let d; do d = today - 1 - Math.floor(Math.random() * 730); while (!ny(at(d, 600)).weekday);
    const got = await fetchBars(at(d - 4, 570), at(d, 960)); if (me !== run) return;
    if (read(got, { now: at(d, 960) }).range) { bars = got; day = d; cur = at(d, 600); break; }
    if (k === 3) return load('Couldn\'t load prices from Coinbase. Check your internet, then click New day.'), $('day').disabled = false;
  }
  build({ data: bars.map(theirs) }); await chart.ready(); if (me !== run) return;
  await chart.replay.start({ from: cur - M5 }); if (me !== run) return;
  frame();
  chart.on('replay:step', ({ cursorTime }) => { if (me !== run) return; cur = cursorTime + M5; frame(); show(); });
  chart.on('replay:end', () => { if (me !== run) return; cur = at(day, 960); show(); });
  load(''); lockPrac(false); show();
}
const lockPrac = x => ['next', 'play', 'fin', 'buy', 'sell', 'day'].forEach(i => $(i).disabled = x);
// Keep the whole session so far on screen, with room on the right.
function frame() { chart.setVisibleRange({ from: at(day, 540), to: Math.max(at(day, 750), cur + 36e5) }); }
let playing = false; function stopPlay() { if (playing) { playing = false; try { chart.replay.pause(); } catch {} } $('play').textContent = 'Play'; }
const step = () => { if (!chart || cur >= at(day, 960)) return; chart.replay.step(); };
function finish() { stopPlay(); let n = 0; while (cur < at(day, 960) && n++ < 90) { const was = cur; chart.replay.step(); if (cur === was) break; } }

// Live: the chart streams every tick; the coach refreshes once each candle has closed.
async function live() {
  const me = ++run; clearTimeout(timer); stopPlay(); load('Loading live prices'); bars = []; order = null;
  cur = Math.floor(Date.now() / M5) * M5; day = ny(cur).day;
  build({ symbol: 'coinbase:' + S.mk, bars: 600, live: true }); chart.data.registerProvider('coinbase', feed);
  chart.on('load:end', ({ bars: n }) => { if (me !== run) return; if (n) { const t = Date.now(); chart.setVisibleRange({ from: Math.max(at(day, 540), 0) < t - 36e5 ? Math.max(at(day, 540), t - 8 * 36e5) : t - 4 * 36e5, to: t + 36e5 }); } load(n ? '' : 'Couldn\'t load prices from Coinbase. Check your internet, then click Live again.'); });
  let tries = 0;
  const tick = async () => {
    const now = Math.floor(Date.now() / M5) * M5;
    try {
      const d = ny(now).day, got = await fetchBars(at(d - 4, 570), now); if (me !== run) return;
      const fresh = got.length && got[got.length - 1].t === now - M5;
      if (fresh || ++tries > 8) { tries = 0; bars = got; day = d; cur = now; show(); }
      timer = setTimeout(tick, fresh ? now + M5 + 1500 - Date.now() : 2000);
    } catch { if (me === run) timer = setTimeout(tick, 5000); }
  };
  tick();
}

function mode(m) { S.mode = m; $('mP').setAttribute('aria-pressed', m === 'practice'); $('mL').setAttribute('aria-pressed', m === 'live'); $('cp').hidden = true; for (const i of ['t', 'a', 'why', 'les']) $(i).textContent = ''; $('v').className = ''; (m === 'practice' ? practice : live)().catch(e => { console.error(e); load('Something went wrong loading the chart. Click ' + (m === 'practice' ? 'New day' : 'Live') + ' to try again.'); $('day').disabled = false; }); }
$('mP').onclick = () => mode('practice'); $('mL').onclick = () => mode('live'); $('day').onclick = () => mode('practice');
$('mk').value = S.mk; $('mk').onchange = () => { S.mk = $('mk').value; keep(); mode(S.mode); };
$('hide').checked = S.hide; $('hide').onchange = () => { S.hide = $('hide').checked; keep(); if (bars.length) show(); };
$('cost').value = S.cost; $('cost').onchange = () => { const c = parseFloat($('cost').value); if (c >= 0 && c <= 1) { S.cost = c; keep(); if (bars.length) show(); } else $('cost').value = S.cost; };
$('buy').onclick = () => { order = { dir: 1, t: cur - M5 }; show(); }; $('sell').onclick = () => { order = { dir: -1, t: cur - M5 }; show(); };
$('next').onclick = () => { stopPlay(); step(); }; $('fin').onclick = finish;
$('play').onclick = () => { if (playing) return stopPlay(); playing = true; $('play').textContent = 'Pause'; chart.replay.play(900); };
$('cp').onclick = () => { window.coach.send('copy', ticket); $('cp').textContent = 'Copied'; setTimeout(() => $('cp').textContent = 'Copy ticket for homebase', 1500); };
$('rs').onclick = () => { if (confirm('Clear your practice score?')) { score = []; store('coach.score', score); if (bars.length) show(); } };
mode('practice');
