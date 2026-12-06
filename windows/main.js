// Missing Sound for Windows (Electron). The same Python engine as the Mac app; this process
// installs the runtime (engine/bootstrap.ps1), runs the engine, and updates from GitHub Releases.
//
//   npm start                              run from source (also works on macOS, for development)
//   APP_DATA=<dir> npm start               use another data folder (tests)
//   APP_RUNTIME=<dir> APP_MODELS=<dir>     use an installed runtime / model folder (tests)
//   APP_SHOTS=<dir> npm start              save a PNG of every page with sample data, then quit (no engine)
//   APP_SELFTEST=1 npm start               generate, fix a part, merge and delete with the real engine, then quit
//   APP_LANG=en|tr npm start               run in this language; the choice of such a run is not stored (tests, shots)
const { app, BrowserWindow, ipcMain, dialog, shell, Menu, session } = require('electron')
const { spawn } = require('node:child_process')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const { EngineClient, LineBuffer } = require('./lib/engine')
const { Lang, L } = require('./renderer/format.js')

const isWin = process.platform === 'win32'
const env = process.env

// MARK: Paths (mirrors the Mac app's Paths.swift)
const support = isWin
  ? path.join(env.APPDATA || path.join(os.homedir(), 'AppData', 'Roaming'), 'SesStudyosu')
  : process.platform === 'darwin'
    ? path.join(os.homedir(), 'Library', 'Application Support', 'SesStudyosu-Electron')
    : path.join(os.homedir(), '.ses-studyosu')
const P = {
  data: env.APP_DATA || support,
  runtime: env.APP_RUNTIME || path.join(support, 'runtime'),
  models: env.APP_MODELS || path.join(support, 'modeller'),
  engine: env.APP_ENGINE || (app.isPackaged ? path.join(process.resourcesPath, 'engine') : path.join(__dirname, '..', 'engine')),
}
P.python = isWin ? path.join(P.runtime, 'venv', 'Scripts', 'python.exe') : path.join(P.runtime, 'venv', 'bin', 'python')
P.logs = path.join(support, 'logs')
P.log = path.join(P.logs, env.APP_DATA ? 'engine-test.log' : 'engine.log')
// Electron's own files (cache, cookies) stay out of the engine's data folder
app.setPath('userData', path.join(support, 'app'))

// MARK: Language (English by default; Settings > General changes it)
// This process owns the choice: it needs it for the menu, the dialogs and SES_LANG, and keeps
// it in language.json in the userData folder. APP_LANG pins it; a pinned run stores nothing.
const langFile = path.join(app.getPath('userData'), 'language.json')
const langPinned = Lang.parse(env.APP_LANG) != null
function storedLanguage() { try { return JSON.parse(fs.readFileSync(langFile, 'utf8')).lang } catch { return null } }
Lang.set(Lang.resolve(env.APP_LANG, langPinned ? null : storedLanguage()))

/// Makes `value` the app's language: the menu is rebuilt and the engine's next start uses it.
/// The page tells the running engine itself (`language.set`).
function setLanguage(value) {
  const lang = Lang.parse(value)
  if (lang && lang !== Lang.current) {
    Lang.set(lang)
    if (!langPinned) {
      try { fs.mkdirSync(path.dirname(langFile), { recursive: true }); fs.writeFileSync(langFile, JSON.stringify({ lang }) + '\n') } catch {}
    }
    if (engine) engine.env.SES_LANG = lang
    buildMenu()
  }
  const menu = Menu.getApplicationMenu()
  return { lang: Lang.current, menu: menu ? menu.items.map(i => i.label) : [] }
}

let win = null
let engine = null
let busy = { generating: false, downloading: false }
let quitting = false

const send = (channel, payload) => { if (win && !win.isDestroyed()) win.webContents.send(channel, payload) }

// MARK: Setup (bootstrap.ps1 / bootstrap.sh)
function runBootstrap() {
  return new Promise(resolve => {
    fs.mkdirSync(P.runtime, { recursive: true })
    const script = path.join(P.engine, isWin ? 'bootstrap.ps1' : 'bootstrap.sh')
    const cmd = isWin ? 'powershell.exe' : '/bin/bash'
    const args = isWin
      ? ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', script, P.runtime, P.engine]
      : [script, P.runtime, P.engine]
    let p
    try {
      p = spawn(cmd, args, { windowsHide: true, env: { ...env, PYTHONUTF8: '1', SES_LANG: Lang.current } })
    } catch (e) {
      send('setup', { step: 'uv', status: 'error', message: L(`The setup could not start: ${e.message}`, `Kurulum başlatılamadı: ${e.message}`) })
      return resolve(false)
    }
    const lines = new LineBuffer()
    let ok = false, failed = false
    p.stdout.setEncoding('utf8')
    p.stdout.on('data', chunk => {
      for (const line of lines.push(chunk)) {
        let msg
        try { msg = JSON.parse(line) } catch { continue }
        if (msg.step === 'all' && msg.status === 'done') ok = true
        if (msg.status === 'error') failed = true
        send('setup', msg)
      }
    })
    let stderr = ''
    p.stderr.setEncoding('utf8')
    p.stderr.on('data', t => { stderr = (stderr + t).slice(-600) })
    p.on('error', e => { send('setup', { step: 'uv', status: 'error', message: L(`The setup could not start: ${e.message}`, `Kurulum başlatılamadı: ${e.message}`) }); resolve(false) })
    p.on('exit', code => {
      if (!ok && !failed) send('setup', { step: 'uv', status: 'error', message: L(`The setup stopped halfway (code ${code}). ${stderr.trim()}`, `Kurulum yarıda kesildi (kod ${code}). ${stderr.trim()}`) })
      resolve(ok && code === 0)
    })
  })
}

// MARK: Engine
async function startEngine() {
  fs.mkdirSync(P.logs, { recursive: true })
  fs.mkdirSync(P.data, { recursive: true })
  const client = new EngineClient({
    python: P.python, engineDir: P.engine, logPath: P.log,
    env: { ...env, SES_KLASOR: P.data, HF_HOME: P.models, PYTHONUNBUFFERED: '1', PYTHONIOENCODING: 'utf-8', PYTHONUTF8: '1', SES_LANG: Lang.current },
  })
  client.onEvent = (name, body) => send('engine-event', { name, body })
  client.onFailure = message => { busy = { generating: false, downloading: false }; send('phase', { phase: 'failed', message }) }
  client.onRestart = () => { busy = { generating: false, downloading: false }; send('engine-event', { name: 'engine.restarted', body: {} }) }
  engine = client
  try {
    const ready = await client.start()
    send('phase', { phase: 'ready', engineVersion: ready.engine_version || '' })
  } catch (e) {
    send('phase', { phase: 'failed', message: L(`The voice engine could not start: ${e.message} Details: ${P.log}`, `Ses motoru başlatılamadı: ${e.message} Ayrıntılar: ${P.log}`) })
  }
}

/// Runs the setup, then the engine. The renderer calls this when its window is ready.
async function launch() {
  if (env.APP_SHOTS) return
  if (engine) { engine.shutdown(); engine = null }
  send('phase', { phase: fs.existsSync(P.python) ? 'starting' : 'setup' })
  if (!(await runBootstrap())) return send('phase', { phase: 'setup' })
  send('phase', { phase: 'starting' })
  await startEngine()
}

// MARK: Updates (GitHub Releases, like the Mac app)
let updater = null
let updateState = { state: 'idle', version: '', notes: '', percent: 0, speed: 0, error: '' }
function setUpdate(patch) { updateState = { ...updateState, ...patch }; send('update', updateState) }

function setUpUpdater() {
  if (!app.isPackaged) return
  updater = require('electron-updater').autoUpdater
  updater.autoDownload = false
  updater.autoInstallOnAppQuit = true
  updater.on('checking-for-update', () => setUpdate({ state: 'checking', error: '' }))
  updater.on('update-available', info => setUpdate({
    state: 'available', version: info.version,
    notes: typeof info.releaseNotes === 'string' ? info.releaseNotes.replace(/<[^>]+>/g, '').trim() : '',
  }))
  updater.on('update-not-available', () => setUpdate({ state: 'current' }))
  updater.on('download-progress', p => setUpdate({ state: 'downloading', percent: p.percent, speed: p.bytesPerSecond }))
  updater.on('update-downloaded', () => { setUpdate({ state: 'installing' }); quitting = true; engine?.shutdown(); updater.quitAndInstall(true, true) })
  updater.on('error', e => setUpdate({ state: 'error', error: friendlyUpdateError(e) }))
  updater.checkForUpdates().catch(() => {})
  setInterval(() => { if (updateState.state !== 'downloading') updater.checkForUpdates().catch(() => {}) }, 6 * 3600 * 1000).unref()
}

function friendlyUpdateError(e) {
  const text = String(e && e.message || e)
  if (/latest\.yml|404|Cannot find/i.test(text)) return L("This version's Windows package is not ready yet. Try again in a few minutes.", 'Bu sürümün Windows paketi henüz hazır değil. Birkaç dakika sonra tekrar dene.')
  if (/net::|ENOTFOUND|ETIMEDOUT|ECONN/i.test(text)) return L('Could not reach the update server. Check your internet connection.', 'Güncelleme sunucusuna ulaşılamadı. İnternet bağlantını kontrol et.')
  return text.split('\n')[0].slice(0, 200)
}

// MARK: Window and menu
function createWindow() {
  win = new BrowserWindow({
    width: 1040, height: 720, minWidth: 860, minHeight: 600,
    backgroundColor: '#4b484b', show: false, title: 'Missing Sound',
    autoHideMenuBar: true,
    // The page draws its own top edge; Windows keeps its three window buttons on top of it
    titleBarStyle: 'hidden',
    ...(isWin ? { titleBarOverlay: { color: '#00000000', symbolColor: '#ffffff', height: 36 } } : {}),
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, nodeIntegration: false, sandbox: false },
  })
  win.loadFile(path.join(__dirname, 'renderer', 'index.html'))
  win.once('ready-to-show', () => win.show())
  // From source, page errors go to the terminal
  if (!app.isPackaged) win.webContents.on('console-message', (_e, level, message, line, source) => {
    if (level >= 2) console.error(`[page] ${message} (${path.basename(source)}:${line})`)
  })
  // Links never navigate the app window
  win.webContents.setWindowOpenHandler(({ url }) => { if (/^https:\/\//.test(url)) shell.openExternal(url); return { action: 'deny' } })
  win.webContents.on('will-navigate', e => e.preventDefault())
  win.on('close', e => {
    if (quitting || env.APP_SHOTS || !(busy.generating || busy.downloading)) return
    const choice = dialog.showMessageBoxSync(win, {
      type: 'question', buttons: [L('Quit', 'Çık'), L('Cancel', 'Vazgeç')], defaultId: 1, cancelId: 1,
      message: busy.generating ? L('Generation in progress', 'Seslendirme sürüyor') : L('Downloading the model', 'Model indiriliyor'),
      detail: busy.generating
        ? L('If you quit, generation stops. The generated parts stay on the Parts page; you can continue from there.', 'Çıkarsan üretim durur. Üretilen parçalar Parçalar sayfasında kalır; oradan sürdürebilirsin.')
        : L('If you quit, the download stops. Finished files stay; start again and the rest downloads.', 'Çıkarsan indirme durur. Tamamlanan dosyalar kalır, tekrar başlatınca gerisi iner.'),
    })
    if (choice !== 0) e.preventDefault()
  })
  win.on('closed', () => { win = null })
}

/// Built at start and again whenever the language changes.
function buildMenu() {
  const cmd = (label, accelerator, name) => ({ label, accelerator, click: () => send('menu', name) })
  Menu.setApplicationMenu(Menu.buildFromTemplate([
    { label: L('File', 'Dosya'), submenu: [
      cmd(L('Clone a Voice…', 'Ses Klonla…'), 'CmdOrCtrl+N', 'new-voice'),
      cmd(L('Open Text…', 'Metin Aç…'), 'CmdOrCtrl+O', 'open-text'),
      cmd(L('Save Text', 'Metni Kaydet'), 'CmdOrCtrl+S', 'save-text'),
      { type: 'separator' },
      cmd(L('Settings…', 'Ayarlar…'), 'CmdOrCtrl+,', 'settings'),
      cmd(L('Check for Updates…', 'Güncellemeleri Denetle…'), undefined, 'check-updates'),
      { type: 'separator' },
      { label: L('Exit', 'Çık'), role: 'quit' },
    ] },
    { label: L('Edit', 'Düzen'), submenu: [
      { label: L('Undo', 'Geri Al'), role: 'undo' }, { label: L('Redo', 'Yinele'), role: 'redo' }, { type: 'separator' },
      { label: L('Cut', 'Kes'), role: 'cut' }, { label: L('Copy', 'Kopyala'), role: 'copy' }, { label: L('Paste', 'Yapıştır'), role: 'paste' },
      { label: L('Select All', 'Tümünü Seç'), role: 'selectAll' },
    ] },
    { label: L('Voiceover', 'Seslendirme'), submenu: [
      cmd(L('Generate', 'Seslendir'), 'CmdOrCtrl+Enter', 'generate'),
      cmd(L('Split into Parts', 'Parçalara Böl'), 'CmdOrCtrl+Shift+Enter', 'split'),
      cmd(L('Stop', 'Durdur'), 'CmdOrCtrl+.', 'stop'),
      { type: 'separator' },
      cmd(L('Merge Parts', 'Parçaları Birleştir'), 'CmdOrCtrl+B', 'merge'),
      cmd(L('Generate Missing Parts', 'Eksik Parçaları Üret'), 'CmdOrCtrl+R', 'generate-missing'),
      { type: 'separator' },
      cmd(L('Play / Pause', 'Oynat / Duraklat'), undefined, 'play'),
    ] },
    { label: L('View', 'Görünüm'), submenu: [
      cmd(L('Generate', 'Seslendir'), 'CmdOrCtrl+1', 'page-generate'),
      cmd(L('My Voices', 'Seslerim'), 'CmdOrCtrl+2', 'page-voices'),
      cmd(L('Parts', 'Parçalar'), 'CmdOrCtrl+3', 'page-parts'),
      cmd(L('History', 'Geçmiş'), 'CmdOrCtrl+4', 'page-history'),
      { type: 'separator' },
      { label: L('Full Screen', 'Tam Ekran'), role: 'togglefullscreen' },
    ] },
  ]))
}

/// The packaged app carries its version; from source it is the repo's VERSION file.
function appVersion() {
  if (app.isPackaged) return app.getVersion()
  try { return fs.readFileSync(path.join(P.engine, '..', 'VERSION'), 'utf8').trim() } catch { return app.getVersion() }
}

// MARK: Calls from the page
function registerIPC() {
  ipcMain.handle('launch', () => { launch() })
  ipcMain.handle('info', () => ({
    version: appVersion(), platform: process.platform, packaged: app.isPackaged,
    paths: { data: P.data, models: P.models, log: P.log }, shots: !!env.APP_SHOTS, selftest: !!env.APP_SELFTEST, update: updateState,
    lang: Lang.current, langPinned,
  }))
  ipcMain.handle('set-language', (_e, lang) => setLanguage(lang))
  ipcMain.handle('engine', async (_e, method, params) => {
    if (!engine) return { error: { message: L('The voice engine is not running.', 'Ses motoru çalışmıyor.'), kind: 'internal' } }
    try { return { result: await engine.call(method, params || {}) } }
    catch (e) { return { error: { message: e.message, kind: e.kind || 'internal' } } }
  })
  ipcMain.on('busy', (_e, state) => { busy = state; if (win) win.setProgressBar(state.progress ?? -1) })
  ipcMain.handle('choose-file', async (_e, kind) => {
    const filters = kind === 'audio'
      // m4a needs macOS's afconvert or an ffmpeg on PATH; Windows offers what the engine reads by itself
      ? [{ name: L('Audio files', 'Ses dosyaları'), extensions: isWin ? ['wav', 'mp3', 'flac', 'ogg'] : ['wav', 'mp3', 'flac', 'ogg', 'm4a'] }]
      : [{ name: L('Text', 'Metin'), extensions: ['txt', 'md', 'markdown'] }]
    const r = await dialog.showOpenDialog(win, { properties: ['openFile'], filters })
    return r.canceled ? null : r.filePaths[0]
  })
  ipcMain.handle('choose-folder', async () => {
    const r = await dialog.showOpenDialog(win, { properties: ['openDirectory'] })
    return r.canceled ? null : r.filePaths[0]
  })
  ipcMain.handle('read-text', (_e, file) => {
    if (!/\.(txt|md|markdown)$/i.test(file)) throw new Error(L('Only .txt and .md files can be opened.', 'Yalnızca .txt ve .md dosyaları açılır.'))
    const buf = fs.readFileSync(file)
    const text = buf.toString('utf8')
    // Not UTF-8 (old Windows-1254 files): read as Turkish ANSI
    return { name: path.basename(file).replace(/\.[^.]+$/, ''), file: path.basename(file),
             text: text.includes('�') ? new TextDecoder('windows-1254').decode(buf) : text.replace(/^﻿/, '') }
  })
  ipcMain.handle('save-recording', (_e, bytes) => {
    const file = path.join(os.tmpdir(), `ses-kayit-${Date.now()}.wav`)
    fs.writeFileSync(file, Buffer.from(bytes))
    return file
  })
  ipcMain.handle('reveal', (_e, file) => { if (fs.existsSync(file)) shell.showItemInFolder(file); else shell.openPath(path.dirname(file)) })
  ipcMain.handle('confirm', async (_e, { message, detail, action }) => {
    const r = await dialog.showMessageBox(win, { type: 'warning', buttons: [action || L('Delete', 'Sil'), L('Cancel', 'Vazgeç')], defaultId: 1, cancelId: 1, message, detail })
    return r.response === 0
  })
  ipcMain.on('drag', (e, file) => {
    if (fs.existsSync(file)) e.sender.startDrag({ file, icon: path.join(__dirname, 'renderer', 'drag.png') })
  })
  ipcMain.handle('update-check', () => {
    if (!updater) return setUpdate({ state: 'error', error: L('Updates work only in the installed app.', 'Güncelleme yalnızca kurulu sürümde çalışır.') })
    updater.checkForUpdates().catch(() => {})
  })
  ipcMain.handle('update-install', () => { if (updater) { setUpdate({ state: 'downloading', percent: 0, speed: 0 }); updater.downloadUpdate().catch(() => {}) } })
  ipcMain.handle('shot', async (_e, name) => {
    fs.mkdirSync(env.APP_SHOTS, { recursive: true })
    const image = await win.webContents.capturePage()
    fs.writeFileSync(path.join(env.APP_SHOTS, `${name}.png`), image.toPNG())
  })
  ipcMain.on('shots-done', () => { quitting = true; app.quit() })
  ipcMain.on('selftest-done', (_e, results) => {
    for (const r of results) console.log(`${r.ok ? 'ok  ' : 'FAIL'} ${r.name}${r.detail ? ` (${r.detail})` : ''}`)
    const failed = results.filter(r => !r.ok).length
    console.log(failed ? `${failed} check(s) failed` : `all ${results.length} checks passed`)
    quitting = true; engine?.shutdown(); setTimeout(() => app.exit(failed ? 1 : 0), 500)
  })
}

// MARK: App
if (!app.requestSingleInstanceLock()) {
  app.quit()
} else {
  app.on('second-instance', () => { if (win) { if (win.isMinimized()) win.restore(); win.focus() } })
  app.whenReady().then(() => {
    if (isWin) app.setAppUserModelId('com.firewallstudio.sesstudyosu')
    // The page records the microphone for "Clone a voice"; nothing else is allowed.
    session.defaultSession.setPermissionRequestHandler((_wc, permission, cb) => cb(permission === 'media' || permission === 'notifications'))
    registerIPC()
    buildMenu()
    createWindow()
    setUpUpdater()
  })
  app.on('window-all-closed', () => app.quit())
  app.on('before-quit', () => { quitting = quitting || !(busy.generating || busy.downloading); engine?.shutdown() })
}
