const { contextBridge, ipcRenderer } = require('electron');
const OUT = ['pick', 'look', 'start', 'stop', 'copy', 'set', 'key', 'area', 'chart'], IN = ['state', 'result', 'failed', 'marks'];
contextBridge.exposeInMainWorld('coach', {
  send: (ch, v) => { if (OUT.includes(ch)) ipcRenderer.send(ch, v); },
  on: (ch, f) => { if (IN.includes(ch)) ipcRenderer.on(ch, (_e, v) => f(v)); },
});
