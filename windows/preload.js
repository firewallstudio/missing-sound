// The only bridge between the page and the main process.
const { contextBridge, ipcRenderer, webUtils } = require('electron')
const { pathToFileURL } = require('node:url')

const on = channel => handler => ipcRenderer.on(channel, (_e, payload) => handler(payload))

contextBridge.exposeInMainWorld('studio', {
  launch: () => ipcRenderer.invoke('launch'),
  info: () => ipcRenderer.invoke('info'),
  /// Stores the app's language ("en" or "tr") and rebuilds the menu; resolves with { lang, menu }.
  setLanguage: lang => ipcRenderer.invoke('set-language', lang),
  /// Resolves with the result, or rejects with { message, kind } (kind "user": show as it is).
  call: async (method, params) => {
    const r = await ipcRenderer.invoke('engine', method, params)
    if (r.error) throw r.error
    return r.result
  },
  onPhase: on('phase'),
  onSetup: on('setup'),
  onEvent: on('engine-event'),
  onMenu: on('menu'),
  onUpdate: on('update'),
  setBusy: state => ipcRenderer.send('busy', state),
  chooseFile: kind => ipcRenderer.invoke('choose-file', kind),
  chooseFolder: () => ipcRenderer.invoke('choose-folder'),
  readText: file => ipcRenderer.invoke('read-text', file),
  saveRecording: bytes => ipcRenderer.invoke('save-recording', bytes),
  reveal: file => ipcRenderer.invoke('reveal', file),
  confirm: options => ipcRenderer.invoke('confirm', options),
  drag: file => ipcRenderer.send('drag', file),
  checkUpdates: () => ipcRenderer.invoke('update-check'),
  installUpdate: () => ipcRenderer.invoke('update-install'),
  fileURL: file => pathToFileURL(file).href,
  pathOf: file => webUtils.getPathForFile(file),
  shot: name => ipcRenderer.invoke('shot', name),
  shotsDone: () => ipcRenderer.send('shots-done'),
  selfTestDone: results => ipcRenderer.send('selftest-done', results),
})
