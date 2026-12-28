// Chart coach. Area selection idea from SnapScalp (MIT, see LICENSE-SnapScalp).
// It only looks at the screen. It never clicks, types or talks to Vest.
const { app, BrowserWindow, ipcMain, screen, desktopCapturer, globalShortcut, safeStorage, clipboard, systemPreferences, shell, session } = require('electron');
const path = require('path'), fs = require('fs');
const sdk = require('@anthropic-ai/sdk'), Anthropic = sdk.default || sdk;
const brain = require('./brain.js');

let panel, marks, picker, chartWin, timer, hide, ctl = null, running = false, memKey = '', area = null;
const file = () => path.join(app.getPath('userData'), 'settings.json');
let S = { cap: 40, late: false, draw: true, day: '', looks: 0, cost: 0 };
const save = () => { try { fs.writeFileSync(file(), JSON.stringify(S), { mode: 0o600 }); } catch (e) { console.error('Could not save settings:', e.message); } };
const today = () => { const d = brain.ny(Date.now()).day; if (S.day !== d) { S.day = d; S.looks = 0; S.cost = 0; } };
const key = () => { if (memKey) return memKey; try { return S.key ? safeStorage.decryptString(Buffer.from(S.key, 'base64')) : ''; } catch { return ''; } };
const send = (ch, v) => { if (panel && !panel.isDestroyed()) panel.webContents.send(ch, v); };
const state = msg => { today(); send('state', { running, busy: !!ctl, area: !!area, saved: !!key(), cap: S.cap, late: S.late, draw: S.draw, looks: S.looks, cost: S.cost, msg }); };
const web = { contextIsolation: true, nodeIntegration: false, sandbox: true, preload: path.join(__dirname, 'preload.js') };

function openPanel() {
  panel = new BrowserWindow({ width: 380, height: 620, minWidth: 320, alwaysOnTop: true, title: 'Chart coach', webPreferences: web });
  panel.setMenuBarVisibility(false); panel.setContentProtection(true); // keeps this window out of its own screenshots
  panel.loadFile('panel.html'); panel.webContents.on('did-finish-load', () => state());
  panel.on('closed', () => { panel = null; app.quit(); });
}

function openChart() {
  if (chartWin) return chartWin.focus();
  chartWin = new BrowserWindow({ width: 1240, height: 780, minWidth: 420, minHeight: 560, title: 'Practice chart', webPreferences: web });
  chartWin.setMenuBarVisibility(false); chartWin.loadFile('chart.html');
  chartWin.webContents.setWindowOpenHandler(({ url }) => { if (/^https:\/\/velacharts\.dev(\/|$)/.test(url)) shell.openExternal(url); return { action: 'deny' }; });
  chartWin.webContents.on('will-navigate', e => e.preventDefault());
  chartWin.on('closed', () => { chartWin = null; });
}

function pick() {
  if (picker) return;
  const d = screen.getDisplayNearestPoint(screen.getCursorScreenPoint());
  picker = new BrowserWindow({ ...d.bounds, frame: false, transparent: true, alwaysOnTop: true, skipTaskbar: true, resizable: false, movable: false, enableLargerThanScreen: true, webPreferences: web });
  picker.displayId = d.id; picker.setAlwaysOnTop(true, 'screen-saver'); picker.setBounds(d.bounds); picker.loadFile('select.html'); picker.focus();
  picker.on('closed', () => { picker = null; });
}

async function capture() {
  const d = screen.getAllDisplays().find(x => x.id === area.displayId);
  if (!d) throw new Error('That screen is gone. Select the area again.');
  if (process.platform === 'darwin' && systemPreferences.getMediaAccessStatus('screen') === 'denied') throw new Error('Allow Chart coach (Electron) under System Settings, Privacy & Security, Screen Recording. Then restart it.');
  if (marks && !marks.isDestroyed()) marks.hide();
  await new Promise(r => setTimeout(r, 150));
  const size = { width: Math.round(d.size.width * d.scaleFactor), height: Math.round(d.size.height * d.scaleFactor) };
  const all = await desktopCapturer.getSources({ types: ['screen'], thumbnailSize: size });
  const src = all.find(s => s.display_id === String(d.id)) || (all.length === 1 ? all[0] : null);
  if (!src || src.thumbnail.isEmpty()) throw new Error("Couldn't capture the screen. Check screen recording permission.");
  const got = src.thumbnail.getSize(), kx = got.width / d.size.width, ky = got.height / d.size.height;
  const crop = src.thumbnail.crop({ x: Math.round(area.x * kx), y: Math.round(area.y * ky), width: Math.round(area.width * kx), height: Math.round(area.height * ky) });
  const c = crop.getSize(), [width, height] = brain.fitSize(c.width, c.height);
  const img = width === c.width ? crop : crop.resize({ width, height, quality: 'best' });
  return { png: img.toPNG().toString('base64'), width, height };
}

function draw(list) {
  const d = screen.getAllDisplays().find(x => x.id === area.displayId);
  if (!S.draw || !list.length || !d) return;
  const box = { x: d.bounds.x + area.x, y: d.bounds.y + area.y, width: area.width, height: area.height };
  if (!marks || marks.isDestroyed()) {
    marks = new BrowserWindow({ ...box, frame: false, transparent: true, focusable: false, skipTaskbar: true, resizable: false, hasShadow: false, show: false, webPreferences: web });
    marks.setIgnoreMouseEvents(true); marks.setAlwaysOnTop(true, 'screen-saver'); marks.setContentProtection(true); marks.loadFile('marks.html');
    marks.webContents.once('did-finish-load', () => marks.webContents.send('marks', list));
  } else marks.webContents.send('marks', list);
  marks.setBounds(box); marks.showInactive();
  clearTimeout(hide); hide = setTimeout(() => marks && !marks.isDestroyed() && marks.hide(), 60000); // the chart moves, so old marks would mislead
}

function explain(e) {
  if (e instanceof Anthropic.AuthenticationError || /authentication|apiKey|credentials/i.test(e.message)) return 'Claude needs an API key. Check the one you entered.';
  if (e instanceof Anthropic.RateLimitError) return 'Too many requests or out of credit. Try again shortly.';
  if (e instanceof Anthropic.APIConnectionError) return "Couldn't reach Claude. Check your internet.";
  if (e instanceof Anthropic.APIError) return /credit|billing/i.test(e.message) ? 'Your API account is out of credit.' : `Claude returned an error (${e.status}).`;
  return e.message;
}

async function lookNow() {
  if (ctl) return;
  if (!area) return state('Select your chart first.');
  today(); if (S.looks >= S.cap) return state(`Daily limit of ${S.cap} looks reached.`);
  const mine = ctl = new AbortController(); state('Looking at your chart');
  let msg = '';
  try {
    const shot = await capture(), ms = Date.now();
    if (mine.signal.aborted) return;
    S.looks++; save();
    const k = key(), r = await brain.look(new Anthropic(k ? { apiKey: k } : {}), { ...shot, ms, signal: mine.signal });
    S.cost += r.cost; if (mine.signal.aborted) return;
    send('result', r); draw(r.marks);
  } catch (e) { S.cost += e.cost || 0; if (!mine.signal.aborted) { msg = explain(e); send('failed', msg); } }
  finally { save(); ctl = null; state(msg); }
}

function plan() { clearTimeout(timer); if (!running) return; timer = setTimeout(() => { if (brain.shouldLook(Date.now(), S.late)) lookNow(); plan(); }, brain.nextLookIn(Date.now())); }
function stop() { running = false; clearTimeout(timer); ctl?.abort(); if (marks && !marks.isDestroyed()) marks.hide(); state('Stopped'); }

app.whenReady().then(() => {
  try { S = { ...S, ...JSON.parse(fs.readFileSync(file(), 'utf8')) }; } catch {}
  const on = (ch, f) => ipcMain.on(ch, (e, v) => { if (panel && e.sender === panel.webContents) f(v); });
  on('pick', pick); on('look', lookNow); on('stop', stop);
  on('start', () => { if (!area) return state('Select your chart first.'); running = true; plan(); state('Watching. Next look is after this candle closes.'); });
  on('chart', openChart);
  on('copy', t => { clipboard.writeText(String(t).slice(0, 300)); state('Copied. Paste it into your homebase ticket.'); });
  on('set', v => { if (Number.isInteger(v.cap) && v.cap > 0 && v.cap <= 200) S.cap = v.cap; S.late = !!v.late; S.draw = !!v.draw; if (!S.draw && marks && !marks.isDestroyed()) marks.hide(); save(); state(); });
  on('key', v => { memKey = String(v).trim(); delete S.key;
    const safe = safeStorage.isEncryptionAvailable() && !(process.platform === 'linux' && safeStorage.getSelectedStorageBackend() === 'basic_text');
    if (memKey && safe) S.key = safeStorage.encryptString(memKey).toString('base64');
    save(); state(!memKey ? 'Key removed' : safe ? 'Key saved on this computer' : 'Key kept until you close the app'); });
  ipcMain.on('area', (e, a) => { if (!picker || e.sender !== picker.webContents) return;
    if (a && a.width >= 200 && a.height >= 150) { area = { x: a.x, y: a.y, width: a.width, height: a.height, displayId: picker.displayId }; state('Chart selected'); } else state(a ? 'That area is too small. Try again.' : 'Selection cancelled');
    picker.close(); });
  ipcMain.on('copy', (e, t) => { if (chartWin && e.sender === chartWin.webContents) clipboard.writeText(String(t).slice(0, 300)); });
  // Coinbase's price feed is public. This lets the chart page read it from a local file.
  session.defaultSession.webRequest.onHeadersReceived({ urls: ['https://api.exchange.coinbase.com/*'] }, (d, cb) => {
    const h = Object.fromEntries(Object.entries(d.responseHeaders || {}).filter(([k]) => k.toLowerCase() !== 'access-control-allow-origin'));
    cb({ responseHeaders: { ...h, 'Access-Control-Allow-Origin': ['*'] } });
  });
  openPanel();
  globalShortcut.register('CommandOrControl+Shift+L', lookNow); globalShortcut.register('CommandOrControl+Shift+A', pick);
});
app.on('window-all-closed', () => app.quit());
app.on('will-quit', () => { globalShortcut.unregisterAll(); ctl?.abort(); });
