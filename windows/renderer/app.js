// The window's pages. One state object (S); each region has its own render function so that
// engine events never rebuild a text field somebody is typing in.
'use strict'

const $ = (sel, root = document) => root.querySelector(sel)
const esc = Fmt.escape
/* global studio: the bridge from preload.js */
const store = {
  get(key, fallback) { try { const v = localStorage.getItem(key); return v == null ? fallback : JSON.parse(v) } catch { return fallback } },
  set(key, value) { try { localStorage.setItem(key, JSON.stringify(value)) } catch {} },
}
const DEFAULTS = { exaggeration: 0.5, cfg: 0.5, temperature: 0.8, seed: 0, max_chars: 280, pause_sentence: 220, pause_para: 550, pause_long: 1100, skip_headings: true, auto_merge: false }
// Titles are functions: they are read at every render, in the language of that moment.
const PAGES = [['generate', () => L('Generate', 'Seslendir'), 'wave'], ['voices', () => L('My Voices', 'Seslerim'), 'voices'],
               ['parts', () => L('Parts', 'Parçalar'), 'parts'], ['history', () => L('History', 'Geçmiş'), 'clock']]
const TABS = [['general', () => L('General', 'Genel'), 'gear'], ['generation', () => L('Generation', 'Üretim'), 'sliders'],
              ['models', () => L('Models', 'Modeller'), 'chip'], ['update', () => L('Update', 'Güncelleme'), 'refresh']]
const modelName = key => ({ standart: L('Standard', 'Standart'), turbo: 'Turbo', cokdilli: L('Multilingual', 'Çok dilli') }[key] || key)
/// What the lists hold until the engine names them itself (`options`), in the app's language.
const fallbackLanguages = () => [{ code: 'en', name: L('English', 'İngilizce') }, { code: 'tr', name: L('Turkish', 'Türkçe') }]
const fallbackModels = () => [{ key: 'otomatik', name: L('Automatic', 'Otomatik') }]
const standardStyles = () => [L('Happy', 'Mutlu'), L('Sad', 'Üzgün'), L('Angry', 'Kızgın'), L('Excited', 'Heyecanlı'), L('Calm', 'Sakin'), L('Whisper', 'Fısıltı')]

const S = {
  phase: 'starting', failure: '', setup: newSetup(), info: { version: '', paths: {}, platform: '' },
  page: 'generate', tab: 'general', status: 'starting', engineVersion: '', deviceName: '',
  languages: fallbackLanguages(), modelChoices: fallbackModels(), namesFromEngine: false,
  voices: [], history: [], models: [], texts: [], works: [], workID: null, parts: [], drafts: {},
  styleSuggestions: standardStyles(),
  project: ProjectName.standard(), voiceSlug: store.get('voice', ''), lang: store.get('lang', 'en'), modelKey: store.get('model', 'otomatik'),
  text: '', textStats: null, textNote: '', lastNote: '', settings: { ...DEFAULTS },
  generation: null, download: null, voiceForm: null, alert: null, merging: false,
  selectedEntry: null, player: null, preview: null, collapsed: new Set(store.get('collapsed', [])),
  update: { state: 'idle', version: '', notes: '', percent: 0, speed: 0, error: '' }, updatePopup: false,
  importing: false, importNote: '',
}
const eta = new ETA()
const rate = new TransferRate()
eta.reset()

const call = (method, params) => studio.call(method, params)
const unexpected = message => L(`Unexpected error: ${message}`, `Beklenmeyen hata: ${message}`)
/// Engine errors of kind "user" are shown as they are: the engine writes them in the app's language.
const say = e => (e && e.kind === 'user' ? e.message : unexpected((e && e.message) || e))
const ready = () => S.phase === 'ready'
const isGenerating = () => !!S.generation
const isDownloading = () => !!(S.download && S.download.running)
const isBusy = () => isGenerating() || isDownloading()
const work = () => S.works.find(w => w.id === S.workID) || null
/// The line at the bottom of the sidebar: what the engine is doing, in the current language.
function statusLine() {
  if (S.status === 'setup') return L('Setting up the environment…', 'Çalışma ortamı kuruluyor…')
  if (S.status === 'starting') return L('Starting the voice engine…', 'Ses motoru başlatılıyor…')
  if (S.status === 'failed') return L('The voice engine is not running', 'Ses motoru çalışmıyor')
  if (S.status === 'restarting') return L('The voice engine stopped, restarting…', 'Ses motoru kapandı, yeniden başlatılıyor…')
  return S.deviceName ? L(`Ready · ${S.deviceName}`, `Hazır · ${S.deviceName}`) : L('Voice engine ready', 'Ses motoru hazır')
}
const langName = code => (S.languages.find(l => l.code === code) || {}).name || String(code || '').toUpperCase()

// MARK: Launch and data

async function boot() {
  S.info = await studio.info()
  // The main process owns the language; everything made before this line was in English
  Lang.set(S.info.lang)
  Object.assign(S, { languages: fallbackLanguages(), modelChoices: fallbackModels(), styleSuggestions: standardStyles(), project: ProjectName.standard() })
  S.update = S.info.update || S.update
  studio.onPhase(onPhase)
  studio.onSetup(msg => { applySetup(S.setup, msg); if (!S.setup.skipped && msg.status === 'start') S.phase = S.phase === 'ready' ? 'ready' : 'setup'; renderPhase() })
  studio.onEvent(({ name, body }) => handle(name, body || {}))
  studio.onMenu(menu)
  studio.onUpdate(u => {
    const fresh = u.state === 'available' && S.update.state !== 'available'
    S.update = u
    if (fresh) S.updatePopup = true
    renderSidebar(); renderOverlay(); if (S.page === 'settings' && S.tab === 'update') renderSettings()
  })
  wire()
  renderStatic()
  renderAll()
  if (S.info.shots) return shots()
  studio.launch()
  if (S.info.selftest) selfTest()
}

function onPhase(p) {
  if (p.phase === 'setup') { S.phase = 'setup'; S.status = 'setup' }
  if (p.phase === 'starting') { if (S.phase !== 'setup') S.phase = 'starting'; S.status = 'starting' }
  if (p.phase === 'failed') { S.phase = 'failed'; S.failure = p.message; S.generation = null; S.status = 'failed' }
  if (p.phase === 'ready') { S.phase = 'ready'; S.engineVersion = p.engineVersion || ''; S.status = 'ready'; engineReady() }
  renderAll()
}

async function engineReady() {
  S.generation = null
  if (S.download) S.download.running = false
  // The engine started with SES_LANG; this covers a language chosen while it was starting.
  // An engine that does not know the method answers with an error and keeps its language.
  try { await call('language.set', { lang: Lang.current }) } catch {}
  await reloadAll()
  renderAll()
  await reloadDevice()
}

/// `ping` loads torch (a few seconds the first time); the device name follows the language.
async function reloadDevice() {
  try {
    const r = await call('ping')
    S.deviceName = r.device_name || ''; S.engineVersion = r.engine_version || S.engineVersion
    renderSidebar(); if (S.page === 'settings') renderSettings()
  } catch {}
}

/// The names the engine writes: languages, model choices and emotion suggestions.
async function reloadOptions() {
  let o = null
  try { o = await call('options') } catch {}
  if (!o) return
  S.namesFromEngine = true
  S.languages = o.languages || S.languages; S.modelChoices = o.models || S.modelChoices; S.styleSuggestions = o.styles || S.styleSuggestions
}

// MARK: Language

/// Settings > General > Language: the whole window and the menu change at once, and the engine
/// is told so that what it names (languages, models, emotions, the built-in voice, errors) follows.
async function setLanguage(value) {
  const lang = Lang.parse(value)
  if (!lang || lang === Lang.current) return
  const unnamed = ProjectName.isStandard(S.project)
  Lang.set(lang)
  if (unnamed) S.project = ProjectName.standard()
  if (!S.namesFromEngine || !ready()) Object.assign(S, { languages: fallbackLanguages(), modelChoices: fallbackModels(), styleSuggestions: standardStyles() })
  // Notes written in the old language would stay as they are
  S.lastNote = ''; S.textNote = ''; S.importNote = ''
  renderStatic(); renderAll()
  const answer = await studio.setLanguage(lang)   // stored (unless APP_LANG pins it), menu rebuilt
  if (!ready() || Lang.current !== lang) return answer
  try { await call('language.set', { lang }) } catch {}
  if (Lang.current !== lang) return answer
  await reloadOptions()
  await Promise.all([reload('models'), reload('works'), reload('history')])
  await openWork(S.works.some(w => w.id === S.workID) ? S.workID : (S.works[0] || {}).id, false)
  const d = S.download, m = d && S.models.find(x => x.kind === d.kind)
  if (m) d.name = m.name
  renderAll()
  await reloadDevice()
  return answer
}

async function reloadAll() {
  const get = async (method, fallback) => { try { return await call(method) } catch { return fallback } }
  await reloadOptions()
  S.settings = { ...DEFAULTS, ...(await get('settings.get', {})) }
  S.voices = await get('voices.list', [])
  S.history = await get('history.list', [])
  S.models = await get('models.status', [])
  S.texts = await get('texts.list', [])
  S.works = await get('works.list', [])
  if (!S.voices.some(v => v.slug === S.voiceSlug)) S.voiceSlug = ''
  if (!S.languages.some(l => l.code === S.lang)) S.lang = 'en'
  await openWork(S.works.some(w => w.id === S.workID) ? S.workID : (S.works[0] || {}).id, false)
}

async function reload(what) {
  const methods = { voices: 'voices.list', history: 'history.list', models: 'models.status', texts: 'texts.list', works: 'works.list' }
  try { S[what] = await call(methods[what]) } catch {}
}

// MARK: Engine events

function handle(name, b) {
  const g = S.generation
  switch (name) {
    case 'generate.log':
      if (g) { g.line = b.line || ''; renderRun() }
      break
    case 'generate.progress':
      if (g) { g.done = b.done || 0; g.total = b.total || 0; g.remaining = eta.update(g.done, g.total); renderRun(); syncBusy() }
      break
    case 'generate.work':
      if (g && b.work) {
        g.work = b.work
        reload('works').then(() => openWork(b.work)).then(() => {
          if (S.generation === g && !g.parts.length) g.parts = S.parts.filter(p => p.status !== 'hazir').map(p => p.index)
          renderParts(); renderSidebar()
        })
      }
      break
    case 'generate.part':
      if (g && b.part) g.finished.add(b.part.index)
      if (b.work === S.workID && b.part) partFinished(b.part)
      break
    case 'generate.done': {
      const id = b.work || (g && g.work) || ''
      S.generation = null
      if (b.entry) {   // "Merge when finished" is on: straight to History
        notify(L('Generation finished', 'Seslendirme bitti'), `${b.entry.title} · ${Fmt.clock(b.entry.seconds)}`)
        Promise.all([reload('history'), reload('works')]).then(() => { show(b.entry); renderAll() })
      } else {
        S.page = 'parts'
        S.lastNote = b.failed > 0
          ? L(`${Fmt.count(b.failed, 'part', 'parts')} could not be generated. Regenerate the red ones on Parts.`, `${b.failed} parça üretilemedi. Parçalar'da kırmızı olanları yeniden üret.`)
          : L(`${Fmt.parts(b.ready || 0, b.total || 0)} ready. Listen, fix if needed, then Merge.`, `${Fmt.parts(b.ready || 0, b.total || 0)} hazır. Dinle, gerekirse düzelt, sonra Birleştir.`)
        notify(L('Parts ready', 'Parçalar hazır'), `${(S.works.find(w => w.id === id) || {}).title || ProjectName.standard()} · ${Fmt.parts(b.ready || 0, b.total || 0)}`)
        reload('works').then(() => openWork(id || S.workID)).then(renderAll)
      }
      renderAll()
      break
    }
    case 'generate.stopped': {
      const id = g ? g.work : ''
      S.generation = null
      S.lastNote = L(`Stopped: ${Fmt.parts(b.done || 0, b.total || 0)} ready. You can generate the rest on Parts.`, `Durduruldu: ${Fmt.parts(b.done || 0, b.total || 0)} hazır. Parçalar'da kalanları üretebilirsin.`)
      reload('works').then(() => (id ? openWork(id) : null)).then(renderAll)
      renderAll()
      break
    }
    case 'generate.error':
      S.generation = null
      showAlert(L('Could not generate', 'Seslendirme yapılamadı'), b.kind === 'user' ? b.message : unexpected(b.message || L('Unknown error', 'Bilinmeyen hata')))
      reload('works').then(() => openWork(S.workID)).then(renderAll)
      renderAll()
      break
    case 'models.progress': {
      const d = S.download
      if (!d) break
      d.running = true
      d.downloaded = b.downloaded || 0
      if (b.total > 0) d.total = b.total
      d.speed = rate.update(d.downloaded)
      d.remaining = rate.remaining(d.total)
      renderDownload()
      break
    }
    case 'models.done': {
      const then = S.download && S.download.thenGenerate, job = S.download && S.download.thenJob
      S.download = null
      reload('models').then(() => { renderAll(); if (job) startGeneration(job); else if (then) startGeneration(newJob()) })
      renderAll()
      break
    }
    case 'models.stopped':
      if (S.download) Object.assign(S.download, { running: false, stopped: true, speed: null })
      reload('models').then(renderAll)
      break
    case 'models.error':
      if (S.download) Object.assign(S.download, { running: false, speed: null, error: b.message || L('Download failed.', 'İndirme başarısız.') })
      reload('models').then(renderAll)
      break
    case 'engine.exited':
      S.status = 'restarting'
      S.generation = null
      renderAll()
      break
    case 'engine.restarted':
      S.status = 'ready'
      engineReady()
      break
  }
}

function notify(title, body) {
  if (document.hasFocus()) return
  try { new Notification(title, { body, silent: false }) } catch {}
}

function syncBusy() {
  const g = S.generation, d = S.download
  const progress = g && g.total > 0 ? g.done / g.total : d && d.running && d.total > 0 ? d.downloaded / d.total : -1
  studio.setBusy({ generating: isGenerating(), downloading: isDownloading(), progress })
}

// MARK: Generating

function canGenerate() { return ready() && !isBusy() && S.text.trim().length > 0 }
/// No name in either language is sent empty: the engine then titles the work with the text's first words.
function newJob() { return { text: S.text, project: ProjectName.forEngine(S.project), voice: S.voiceSlug, lang: S.lang, model: S.modelKey } }

function generate() {
  if (!canGenerate()) return
  const kind = Fmt.resolveModel(S.modelKey, S.lang)
  const m = S.models.find(x => x.kind === kind)
  if (m && !m.downloaded) return openDownload(m, true)
  startGeneration(newJob())
}

async function startGeneration(job) {
  if (!ready() || isBusy()) return
  S.lastNote = ''
  eta.reset()
  S.generation = { line: L('Starting…', 'Başlatılıyor…'), done: 0, total: 0, remaining: null, stopping: false, work: job.work || '', parts: job.parts || [], finished: new Set() }
  renderAll()
  try {
    await call('generate.start', { ...S.settings, ...job })
  } catch (e) {
    S.generation = null
    showAlert(L('Could not generate', 'Seslendirme yapılamadı'), say(e))
    renderAll()
  }
}

/// "Split into parts": the text becomes a work with no audio yet; emotions are chosen on Parts, then "Generate".
async function split() {
  if (!canGenerate()) return
  try {
    const w = await call('works.create', { ...S.settings, ...newJob() })
    await reload('works')
    await openWork(w.id, false)
    S.page = 'parts'
    S.lastNote = workStyles().length
      ? L("Split into parts, nothing generated yet. Choose each part's emotion, then press Generate.", "Parçalara bölündü, henüz üretilmedi. Her parçanın duygusunu seç, sonra Üret'e bas.")
      : L('Split into parts, nothing generated yet. Fix the texts, then press Generate. To choose emotions, add an emotion recording under the voice in My Voices.',
          "Parçalara bölündü, henüz üretilmedi. Metinleri düzelt, sonra Üret'e bas. Duygu seçmek için Seslerim'de sesin altına duygu kaydı ekle.")
  } catch (e) { showAlert(L('Could not split into parts', 'Parçalara bölünemedi'), say(e)) }
  renderAll()
}

/// Generates parts of the open work; asks for the work's model first when it is not downloaded.
function startWork(parts) {
  const w = work(), job = { work: S.workID, parts }
  const m = w && S.models.find(x => x.kind === w.model)
  if (m && !m.downloaded) return openDownload(m, false, false, job)
  startGeneration(job)
}

function stop() {
  if (S.generation) { S.generation.stopping = true; renderRun(); renderPartsToolbar() }
  if (isBusy()) call('job.stop').catch(() => {})
}

// MARK: Model download

function openDownload(m, thenGenerate, start = false, thenJob = null) {
  rate.reset()
  S.download = { kind: m.kind, name: m.name, downloaded: m.bytes_on_disk || 0, total: m.approx_bytes || 0, running: false, started: false,
                 stopped: false, error: null, thenGenerate, thenJob, speed: null, remaining: null }
  if (start) startDownload(); else renderOverlay()
}

async function startDownload() {
  const d = S.download
  if (!d || isGenerating()) return
  Object.assign(d, { running: true, started: true, stopped: false, error: null, speed: null, remaining: null })
  rate.reset()
  renderAll()
  try { await call('models.download', { kind: d.kind }) }
  catch (e) { Object.assign(d, { running: false, error: say(e) }); renderAll() }
}

function renderDownload() {
  renderSidebar(); renderOverlay(); syncBusy()
  if (S.page === 'settings' && S.tab === 'models') renderSettings()
}

function liveDownload(d) {
  if (d.speed == null) return L('Measuring speed…', 'Hız ölçülüyor…')
  if (d.speed < 1000) return L('Waiting for the connection…', 'Bağlantı bekleniyor…')
  return [Fmt.speed(d.speed), Fmt.remaining(d.remaining)].filter(Boolean).join(' · ')
}
const amount = (done, total) => `${Fmt.size(done)} / ${Fmt.size(total)}`

// MARK: Texts

async function loadText(name) {
  try { const r = await call('texts.load', { name }); S.text = r.text || ''; S.project = r.name || name; flash(L(`Opened “${name}”.`, `“${name}” açıldı`)) }
  catch (e) { showAlert(L('Could not open the text', 'Metin açılamadı'), say(e)) }
  renderGenerate(); statsSoon()
}

async function saveText() {
  if (!ready() || isBusy() || !S.text.trim() || !S.project.trim()) return
  try { await call('texts.save', { name: S.project.trim(), text: S.text }); await reload('texts'); flash(L(`Saved “${S.project.trim()}”.`, `“${S.project.trim()}” kaydedildi`)) }
  catch (e) { showAlert(L('Could not save the text', 'Metin kaydedilemedi'), say(e)) }
  renderGenerate()
}

async function removeText(name) {
  if (!(await studio.confirm({ message: L(`Delete “${name}”?`, `“${name}” silinsin mi?`), detail: L('The saved text is deleted. This cannot be undone.', 'Kayıtlı metin silinir. Bu geri alınamaz.') }))) return
  try { await call('texts.remove', { name }); await reload('texts') } catch (e) { showAlert(L('Could not delete the text', 'Metin silinemedi'), say(e)) }
  renderGenerate()
}

async function openTextFile(file) {
  if (isBusy()) return
  const chosen = file || await studio.chooseFile('text')
  if (!chosen) return
  try { const r = await studio.readText(chosen); S.text = r.text; S.project = r.name; flash(L(`Opened “${r.file}”.`, `${r.file} yüklendi`)) }
  catch (e) { showAlert(L('Could not open the file', 'Dosya açılamadı'), String(e.message || e).replace(/^Error invoking remote method '[^']+': (Error: )?/, '')) }
  S.page = 'generate'
  renderAll(); statsSoon()
}

let noteTimer = null
function flash(text) {
  S.textNote = text
  clearTimeout(noteTimer)
  noteTimer = setTimeout(() => { S.textNote = ''; renderTextNote() }, 3500)
  renderTextNote()
}

let statsTimer = null
function statsSoon() {
  clearTimeout(statsTimer)
  statsTimer = setTimeout(async () => {
    if (!S.text.trim() || !ready()) { S.textStats = null; return renderTextNote() }
    try {
      const r = await call('text.stats', { text: S.text, max_chars: S.settings.max_chars, skip_headings: S.settings.skip_headings })
      S.textStats = { words: r.words, chunks: r.chunks, minutes: r.minutes }   // worded when shown, so it follows the language
    } catch {}
    renderTextNote()
  }, 400)
}

// MARK: Voices

/// "Clone a voice"; with `styleOf` (a voice) the same window adds an emotion recording to that voice.
function openVoiceForm(file, styleOf = null) {
  if (!ready()) return
  S.voiceForm = { name: file ? Fmt.suggestedVoiceName(file) : '', lang: styleOf ? styleOf.lang : S.lang, note: '', source: 'file', path: file || '', error: null, saving: false,
                  rec: { state: 'idle', seconds: 0 }, styleOf: styleOf ? { slug: styleOf.slug, name: styleOf.name } : null }
  renderOverlay()
  const name = $('#vf-name'); if (name) name.focus()
}

function closeVoiceForm() { Rec.cancel(); S.voiceForm = null; renderOverlay() }

async function saveVoice() {
  const f = S.voiceForm
  if (!f || f.saving) return
  if (!f.name.trim()) { f.error = f.styleOf ? L('Give the emotion a name (for example Happy).', 'Duyguya bir isim ver (örneğin Mutlu).') : L('Give the voice a name.', 'Sese bir isim ver.'); return renderOverlay() }
  if (!f.path) { f.error = f.source === 'file' ? L('Choose a recording file.', 'Bir kayıt dosyası seç.') : L('Record with the microphone first.', 'Önce mikrofonla kayıt yap.'); return renderOverlay() }
  f.saving = true; f.error = null; renderOverlay()
  try {
    if (f.styleOf) {
      await call('voices.add_style', { slug: f.styleOf.slug, name: f.name.trim(), path: f.path })
      await reload('voices')
    } else {
      const v = await call('voices.add', { name: f.name.trim(), path: f.path, lang: f.lang, note: f.note.trim() })
      await reload('voices')
      S.voiceSlug = v.slug || S.voiceSlug; store.set('voice', S.voiceSlug)
    }
    S.voiceForm = null; S.page = 'voices'
  } catch (e) { f.saving = false; f.error = say(e) }
  renderAll()
}

async function removeVoice(slug) {
  const v = S.voices.find(x => x.slug === slug)
  if (!v) return
  if (!(await studio.confirm({ message: L(`Delete “${v.name}”?`, `“${v.name}” silinsin mi?`),
        detail: L('The reference recording and emotion recordings are deleted. Generations made with this voice stay in History.', "Referans kaydı ve duygu kayıtları silinir. Bu sesle yapılmış üretimler Geçmiş'te kalır.") }))) return
  try { await call('voices.remove', { slug }); if (S.voiceSlug === slug) { S.voiceSlug = ''; store.set('voice', '') } await reload('voices') }
  catch (e) { showAlert(L('Could not delete the voice', 'Ses silinemedi'), say(e)) }
  renderAll()
}

async function removeStyle(slug, key) {
  const v = S.voices.find(x => x.slug === slug), s = v && (v.styles || []).find(x => x.key === key)
  if (!s) return
  if (!(await studio.confirm({ message: L(`Delete the emotion “${s.name}”?`, `“${s.name}” duygusu silinsin mi?`),
        detail: L(`This emotion recording of the voice “${v.name}” is deleted. Parts you chose this emotion for are read with the main recording.`,
                  `“${v.name}” sesinin bu duygu kaydı silinir. Bu duyguyu seçtiğin parçalar ana kayıtla okunur.`) }))) return
  if (S.preview && S.preview.key === `${slug}#${key}`) stopPreview()
  try { await call('voices.remove_style', { slug, style: key }); await reload('voices') } catch (e) { showAlert(L('Could not delete the emotion', 'Duygu silinemedi'), say(e)) }
  renderAll()
}

/// Microphone recording for "Clone a voice": raw samples to a 16-bit WAV the engine reads.
const Rec = {
  stream: null, ctx: null, node: null, chunks: [], timer: null, started: 0,
  async start() {
    const f = S.voiceForm
    if (!f) return
    f.path = ''; f.error = null; f.rec = { state: 'asking', seconds: 0 }; renderOverlay()
    try {
      this.stream = await navigator.mediaDevices.getUserMedia({ audio: { channelCount: 1, echoCancellation: false, noiseSuppression: false, autoGainControl: false } })
    } catch { if (S.voiceForm) { S.voiceForm.rec.state = 'denied'; renderOverlay() } return }
    if (!S.voiceForm) return this.release()
    this.ctx = new AudioContext()
    const source = this.ctx.createMediaStreamSource(this.stream)
    this.node = this.ctx.createScriptProcessor(4096, 1, 1)
    this.chunks = []
    this.node.onaudioprocess = e => {
      const data = new Float32Array(e.inputBuffer.getChannelData(0))
      this.chunks.push(data)
      let sum = 0
      for (let i = 0; i < data.length; i += 8) sum += data[i] * data[i]
      const bar = $('#rec-meter'); if (bar) bar.style.width = `${Math.min(100, Math.sqrt(sum / (data.length / 8)) * 400)}%`
    }
    source.connect(this.node); this.node.connect(this.ctx.destination)
    this.started = Date.now()
    f.rec.state = 'recording'; renderOverlay()
    this.timer = setInterval(() => {
      if (!S.voiceForm) return this.cancel()
      S.voiceForm.rec.seconds = (Date.now() - this.started) / 1000
      const el = $('#rec-status'); if (el) el.textContent = recStatus(S.voiceForm.rec)
      if (S.voiceForm.rec.seconds >= 40) this.stop()
    }, 200)
  },
  release() {
    clearInterval(this.timer); this.timer = null
    if (this.node) { this.node.disconnect(); this.node.onaudioprocess = null; this.node = null }
    if (this.stream) { this.stream.getTracks().forEach(t => t.stop()); this.stream = null }
    const rateHz = this.ctx ? this.ctx.sampleRate : 48000
    if (this.ctx) { this.ctx.close().catch(() => {}); this.ctx = null }
    return rateHz
  },
  cancel() { this.release(); this.chunks = [] },
  async stop() {
    const f = S.voiceForm
    const rateHz = this.release()
    if (!f) return
    f.rec.state = 'finished'
    if (f.rec.seconds >= 6) {
      try { f.path = await studio.saveRecording(encodeWav(this.chunks, rateHz)) } catch (e) { f.error = L(`Could not keep the recording: ${e.message || e}`, `Kayıt saklanamadı: ${e.message || e}`) }
      if (!f.name.trim() && !f.styleOf) f.name = L('My voice', 'Benim sesim')
    }
    this.chunks = []
    renderOverlay()
  },
}

function recStatus(r) {
  if (r.state === 'idle') return L('Press the microphone to start', 'Başlamak için mikrofona bas')
  if (r.state === 'asking') return L('Waiting for microphone permission…', 'Mikrofon izni bekleniyor…')
  if (r.state === 'denied') return L('No permission', 'İzin yok')
  if (r.state === 'recording') {
    return r.seconds >= 6 ? L(`Recording · ${Fmt.clock(r.seconds)} · stop to finish`, `Kaydediliyor · ${Fmt.clock(r.seconds)} · bitirmek için dur`)
      : L(`At least ${Math.ceil(6 - r.seconds)} s more`, `En az ${Math.ceil(6 - r.seconds)} sn daha`)
  }
  return r.seconds >= 6 ? L(`Recording ready · ${Fmt.clock(r.seconds)}`, `Kayıt hazır · ${Fmt.clock(r.seconds)}`) : L('Recording too short, at least 6 s', 'Kayıt çok kısa, en az 6 sn')
}

// MARK: Works (parts)

async function openWork(id, render = true) {
  if (!id) { S.workID = null; S.parts = []; S.drafts = {}; if (render) renderParts(); return }
  try {
    const r = await call('works.get', { id })
    if (S.workID !== id) S.drafts = {}
    S.workID = id
    S.parts = r.parts || []
    const i = S.works.findIndex(w => w.id === id)
    if (i >= 0) S.works[i] = { ...S.works[i], ...r, parts: undefined }
    for (const p of S.parts) if (S.drafts[p.index] === p.text) delete S.drafts[p.index]
  } catch {}
  if (render) { renderParts(); renderSidebar() }
}

/// The emotions of the open work's voice; a part with none chosen is read with the main recording.
function workStyles() {
  const w = work(), v = w && w.voice_slug ? S.voices.find(x => x.slug === w.voice_slug) : null
  return (v && v.styles) || []
}

async function setStyle(index, style) {
  const p = S.parts.find(x => x.index === index)
  if (!p || isGenerating() || (p.style || '') === style) return
  try {
    const r = await call('works.set_style', { id: S.workID, index, style })
    if (S.preview && S.preview.kind === 'part' && S.preview.key === index) stopPreview()
    S.parts[S.parts.indexOf(p)] = r
    const w = work(); if (w) { w.merged = ''; w.ready = S.parts.filter(x => x.status === 'hazir').length; w.seconds = S.parts.reduce((n, x) => n + (x.seconds || 0), 0) }
  } catch (e) { showAlert(L('Could not change the emotion', 'Duygu değiştirilemedi'), say(e)) }
  renderParts(); renderSidebar()
}

const draft = p => (S.drafts[p.index] != null ? S.drafts[p.index] : p.text)
const isEdited = p => S.drafts[p.index] != null && S.drafts[p.index].trim() !== p.text.trim() && S.drafts[p.index].trim() !== ''
const missingParts = () => S.parts.filter(p => p.status !== 'hazir')
const canMerge = () => ready() && !isBusy() && !S.merging && S.parts.length > 0 && !missingParts().length && !S.parts.some(isEdited)
/// The part the engine is working on now: the first one of this run that has no result yet.
function busyIndex() {
  const g = S.generation
  if (!g || g.work !== S.workID) return -1
  const next = S.parts.find(p => (g.parts.length ? g.parts.includes(p.index) : true) && !g.finished.has(p.index))
  return next ? next.index : -1
}

function partFinished(part) {
  const i = S.parts.findIndex(p => p.index === part.index)
  if (i < 0) return
  if (S.drafts[part.index] === part.text) delete S.drafts[part.index]
  S.parts[i] = part
  const w = work()
  if (w) {
    w.ready = S.parts.filter(p => p.status === 'hazir').length
    w.failed = S.parts.filter(p => p.status === 'hata').length
    w.seconds = S.parts.reduce((n, p) => n + (p.seconds || 0), 0)
    w.merged = ''
  }
  renderPartRow(part.index)
  const next = busyIndex(); if (next >= 0) renderPartRow(next)
  renderPartsHead(); renderSidebar()
}

async function saveDraft(index) {
  const p = S.parts.find(x => x.index === index)
  if (!p || !isEdited(p) || isGenerating()) return true
  try {
    const r = await call('works.set_text', { id: S.workID, index, text: S.drafts[index].trim() })
    delete S.drafts[index]
    S.parts[S.parts.indexOf(p)] = r.part || r
    const w = work(); if (w) { w.merged = ''; w.ready = S.parts.filter(x => x.status === 'hazir').length }
    return true
  } catch (e) { showAlert(L('Could not change the text', 'Metin değiştirilemedi'), say(e)); return false }
}

async function regenerate(index) {
  if (!ready() || isBusy() || !S.workID) return
  if (!(await saveDraft(index))) return
  startWork([index])
}

async function generateMissing() {
  if (!ready() || isBusy() || !S.workID) return
  for (const p of S.parts.filter(isEdited)) if (!(await saveDraft(p.index))) return renderParts()
  if (!missingParts().length) return renderParts()
  startWork([])
}

async function merge() {
  if (!canMerge()) return
  S.merging = true; renderPartsToolbar()
  try {
    const r = await call('works.merge', { id: S.workID })
    const entry = r.entry || r
    await Promise.all([reload('history'), reload('works')])
    S.lastNote = ''
    show(entry)
  } catch (e) { showAlert(L('Could not merge', 'Birleştirilemedi'), say(e)) }
  S.merging = false
  renderAll()
}

async function removeWork() {
  const w = work()
  if (!w || isGenerating()) return
  if (!(await studio.confirm({ message: L(`Delete the parts of “${w.title}”?`, `“${w.title}” parçaları silinsin mi?`),
        detail: L('The generated parts of this text are deleted. Merged audio in History stays. This cannot be undone.', "Bu metnin üretilmiş parçaları silinir. Geçmiş'teki birleştirilmiş sesler kalır. Bu geri alınamaz.") }))) return
  try { await call('works.remove', { id: w.id }); stopPreview(); await reload('works'); await openWork((S.works[0] || {}).id, false) }
  catch (e) { showAlert(L('Could not delete the parts', 'Parçalar silinemedi'), say(e)) }
  renderAll()
}

// MARK: History and playing

/// Selects a new entry on History and puts it in the player.
function show(entry) {
  S.page = 'history'
  S.collapsed.delete(String(entry.created || '').slice(0, 10))
  select(entry.file)
}

function select(file) {
  const e = S.history.find(x => x.file === file)
  if (!e) return
  S.selectedEntry = file
  if (!S.player || S.player.file !== file) {
    S.player = { file, title: e.title || e.project || ProjectName.standard(), path: e.path }
    const a = $('#audio'); a.src = `${studio.fileURL(e.path)}?t=${Date.now()}`; a.load()
  }
  renderHistory(); renderPlayer()
}

function togglePlay() {
  const a = $('#audio')
  if (!S.player) return
  if (a.paused) { stopPreview(); a.play().catch(() => {}) } else a.pause()
}

async function removeEntry(file) {
  const e = S.history.find(x => x.file === file)
  if (!e) return
  if (!(await studio.confirm({ message: L(`Delete “${e.title}”?`, `“${e.title}” silinsin mi?`), detail: L('The audio file and its text are deleted. This cannot be undone.', 'Ses dosyası ve metni silinir. Bu geri alınamaz.') }))) return
  if (S.player && S.player.file === file) { const a = $('#audio'); a.pause(); a.removeAttribute('src'); a.load(); S.player = null }
  if (S.selectedEntry === file) S.selectedEntry = null
  try { await call('history.remove', { file }); await reload('history') } catch (err) { showAlert(L('Could not delete the generation', 'Üretim silinemedi'), say(err)) }
  renderAll()
}

async function openEntryText(file) {
  const e = S.history.find(x => x.file === file)
  if (!e || isBusy()) return
  try { const r = await call('history.text', { file }); S.text = r.text || ''; S.project = e.project || e.title || ProjectName.standard(); S.page = 'generate'; flash(L('Opened the text from History', 'Metin Geçmiş’ten açıldı')) }
  catch (err) { showAlert(L('Could not open the text', 'Metin açılamadı'), say(err)) }
  renderAll(); statsSoon()
}

/// Parts and reference recordings play outside the player bar.
const previewAudio = new Audio()
function preview(kind, key, path) {
  if (S.preview && S.preview.kind === kind && S.preview.key === key) return stopPreview()
  $('#audio').pause()
  S.preview = { kind, key }
  previewAudio.src = `${studio.fileURL(path)}?t=${Date.now()}`
  previewAudio.play().catch(() => stopPreview())
  renderPreviewMarks()
}
function stopPreview() {
  if (!S.preview) return
  previewAudio.pause(); S.preview = null
  renderPreviewMarks()
}
previewAudio.addEventListener('ended', stopPreview)
function renderPreviewMarks() { if (S.page === 'parts') renderParts(); if (S.page === 'voices') renderVoices() }

// MARK: Settings

let settingsTimer = null
function saveSettingsSoon() {
  clearTimeout(settingsTimer)
  settingsTimer = setTimeout(() => { call('settings.set', S.settings).catch(() => {}); statsSoon() }, 250)
}

async function importFolder() {
  if (S.importing || !ready() || isBusy()) return
  const dir = await studio.chooseFolder()
  if (!dir) return
  S.importing = true; S.importNote = ''; renderSettings()
  try { const r = await call('library.import', { path: dir }); S.importNote = Fmt.imported(r.voices || 0, r.texts || 0, r.outputs || 0); await reloadAll() }
  catch (e) { S.importNote = say(e) }
  S.importing = false
  renderAll()
}

function updateRowAction() {
  const u = S.update
  if (u.state === 'available') { S.updatePopup = true; return renderOverlay() }
  if (u.state === 'downloading' || u.state === 'installing' || u.state === 'checking') return
  studio.checkUpdates()
}

// MARK: Rendering

function showAlert(title, text) { S.alert = { title, text }; renderOverlay() }

/// The texts of index.html: labels, placeholders and tooltips that no render function rebuilds.
/// Called at start and whenever the language changes.
function renderStatic() {
  document.documentElement.lang = Lang.current
  const text = (id, value) => { $(`#${id}`).textContent = value }
  text('title-generate', L('Generate', 'Seslendir')); text('title-voices', L('My Voices', 'Seslerim')); text('title-parts', L('Parts', 'Parçalar'))
  text('title-history', L('History', 'Geçmiş')); text('title-settings', L('Settings', 'Ayarlar'))
  text('label-project', L('Project name', 'Proje adı')); text('label-voice', L('Voice', 'Ses')); text('label-lang', L('Language', 'Dil'))
  text('label-model', L('Model', 'Model')); text('label-text', L('Text', 'Metin'))
  text('drop-text', L('Drop to load the text here', 'Bırak, metin buraya yüklensin'))
  text('drop-voice', L('Drop to clone a voice from this recording', 'Bırak, bu kayıttan ses klonlansın'))
  $('#project').placeholder = ProjectName.standard()
  $('#text').placeholder = L('Paste the text to read aloud here. A blank line is a paragraph, [beat] a long pause.', 'Seslendirilecek metni buraya yapıştır. Boş satır paragraf, [beat] uzun duraklama.')
  $('#texts-button').title = L('Saved texts and open from a file (Ctrl+O)', 'Kayıtlı metinler ve dosyadan aç (Ctrl+O)')
  $('#save-text').title = L('Save the text under the project name (Ctrl+S)', 'Metni proje adıyla kaydet (Ctrl+S)')
  $('#stop').title = L('Stop (Ctrl+.)', 'Durdur (Ctrl+.)')
  $('#split').title = L('Split into parts without generating; choose emotions on Parts, then generate (Ctrl+Shift+Enter)', "Üretmeden parçalara böl; duyguları Parçalar'da seçip sonra üretirsin (Ctrl+Shift+Enter)")
  $('#generate').title = L('Generate (Ctrl+Enter)', 'Seslendir (Ctrl+Enter)')
  $('#new-voice').title = L('Clone a new voice (Ctrl+N)', 'Yeni ses klonla (Ctrl+N)')
  closeTextsMenu()
  // Built once per entry or kept by a cache: make the next render write them again
  $('#player').dataset.file = ''
  for (const id of ['voice', 'lang', 'model']) delete $(`#${id}`).dataset.html
}

function renderAll() {
  renderPhase(); renderSidebar(); renderPage(); renderGenerate(); renderVoices(); renderParts(); renderHistory(); renderSettings(); renderPlayer(); renderOverlay(); syncBusy()
}

function renderPhase() {
  $('#setup').hidden = S.phase !== 'setup'
  $('#failed').hidden = S.phase !== 'failed'
  $('#shell').hidden = S.phase === 'setup' || S.phase === 'failed'
  if (S.phase === 'setup') {
    const s = S.setup
    $('#setup').innerHTML = `
      <div class="brand-mark" style="width:54px;height:54px;border-radius:15px">${icon('wave', 26)}</div>
      <h2>${L('Setting up Missing Sound', 'Missing Sound hazırlanıyor')}</h2>
      <p>${esc(L("On first launch the voice engine's packages are downloaded. It takes a few minutes, depending on your connection; you do not need to install anything else.",
                 'İlk açılışta ses motorunun paketleri indirilir. Bağlantı hızına göre birkaç dakika sürer; başka bir şey kurman gerekmez.'))}</p>
      <div class="panel steps">${SETUP_STEPS.map(id => {
        const state = s.states[id] || 'waiting'
        const mark = state === 'running' ? '<i class="spin"></i>' : state === 'done' ? icon('check', 16).replace('<circle cx="12" cy="12" r="9"/>', '') : state === 'failed' ? icon('x', 10) : ''
        const sub = state === 'running' ? (s.lastLog || s.messages[id] || '') : state === 'waiting' ? '' : (s.messages[id] || '')
        return `<div class="step ${state}"><span class="mark">${mark}</span><div><b>${setupTitle(id)}</b><small>${esc(sub)}</small></div></div>`
      }).join('')}</div>
      ${s.error ? `<div class="error">${icon('alert')}<span>${esc(s.error.message)}</span></div><button class="btn brand" data-act="retry-setup">${L('Try again', 'Tekrar dene')}</button>` : ''}`
  }
  if (S.phase === 'failed') {
    $('#failed').innerHTML = `<span style="color:var(--red)">${icon('alert', 36)}</span><h2>${L('The voice engine is not running', 'Ses motoru çalışmıyor')}</h2><p>${esc(S.failure)}</p>
      <button class="btn brand" data-act="retry-setup">${L('Restart', 'Yeniden başlat')}</button>`
  }
}

function renderSidebar() {
  const w = work(), u = S.update, d = S.download
  const nav = PAGES.map(([id, title, sym]) => {
    let trail = ''
    if (id === 'generate' && isGenerating()) trail = '<span class="trail"><i class="spin mini" style="display:block"></i></span>'
    if (id === 'parts' && w && !w.merged && w.total > 0) trail = `<span class="trail">${w.ready}/${w.total}</span>`
    return `<button class="nav ${S.page === id ? 'on' : ''}" data-act="page" data-page="${id}">${icon(sym)}<span>${title()}</span>${trail}</button>`
  }).join('')
  let panels = ''
  if (u.state === 'downloading' || u.state === 'installing') {
    panels += `<div class="transfer"><div class="thead">${icon('download')}<span class="name">${u.state === 'installing' ? L('Installing the update', 'Güncelleme kuruluyor') : L(`Downloading version ${esc(u.version)}`, `Sürüm ${esc(u.version)} iniyor`)}</span></div>
      <div class="progress" style="margin-top:8px"><i style="width:${Math.round(u.percent || 0)}%"></i></div>
      <div class="sub">${Fmt.percent((u.percent || 0) / 100)}${u.speed ? ` · ${Fmt.speed(u.speed)}` : ''}</div></div>`
  }
  if (d && d.started) {
    const pct = d.total > 0 ? Math.min(100, d.downloaded / d.total * 100) : 0
    panels += `<div class="transfer"><div class="thead">${icon('download')}<span class="name">${esc(d.running ? d.name : d.error ? L('Download interrupted', 'İndirme kesildi') : L('Download stopped', 'İndirme durdu'))}</span>
      ${d.running ? `<button class="iconbtn" data-act="download-stop" title="${L('Stop the download', 'İndirmeyi durdur')}">${icon('pause', 10)}</button>`
                  : `<button class="iconbtn" data-act="download-start" title="${L('Resume the download', 'İndirmeyi sürdür')}">${icon('play', 10)}</button><button class="iconbtn" data-act="download-close" title="${L('Close', 'Kapat')}">${icon('x', 10)}</button>`}</div>
      <div class="progress" style="margin-top:8px"><i style="width:${pct}%"></i></div>
      <div class="sub">${amount(d.downloaded, d.total)} · ${Fmt.percent(pct / 100)}</div>
      <div class="sub">${esc(d.error || (d.running ? liveDownload(d) : L('Resume to continue where it stopped', 'Sürdürünce kaldığı yerden devam eder')))}</div></div>`
  }
  const updateTrail = u.state === 'available' ? `<span class="trail pill">${L('New', 'Yeni')} ${esc(u.version)}</span>`
    : u.state === 'checking' ? '<span class="trail"><i class="spin mini" style="display:block"></i></span>'
    : `<span class="trail">${esc(S.info.version)}</span>`
  $('#sidebar').innerHTML = `
    <div class="brand-row"><span class="brand-mark">${icon('wave', 13)}</span>Missing Sound</div>
    ${nav}<span class="spacer"></span>${panels}
    <button class="nav ${S.page === 'settings' ? 'on' : ''}" data-act="page" data-page="settings" title="${L('Settings (Ctrl+,)', 'Ayarlar (Ctrl+,)')}">${icon('gear')}<span>${L('Settings', 'Ayarlar')}</span><span class="trail">Ctrl+,</span></button>
    <button class="nav" data-act="update-row" title="${u.state === 'available' ? L('Show the new version', 'Yeni sürümü göster') : L('Check for updates', 'Güncellemeleri denetle')}">${icon('refresh')}<span>${L('Update', 'Güncelleme')}</span>${updateTrail}</button>
    <div class="status" title="${S.engineVersion ? `${L('Voice engine', 'Ses motoru')} ${esc(S.engineVersion)}` : ''}"><i class="dot ${ready() ? 'ok' : ''}"></i><span>${esc(statusLine())}</span></div>`
}

function renderPage() {
  for (const id of ['generate', 'voices', 'parts', 'history', 'settings']) $(`#page-${id}`).hidden = S.page !== id
  if (S.page === 'parts') fitAll()
}

function options(select, items, value) {
  const html = items.map(([v, name]) => `<option value="${esc(v)}">${esc(name)}</option>`).join('')
  if (select.dataset.html !== html) { select.innerHTML = html; select.dataset.html = html }
  if (select.value !== value) select.value = value
}

function renderGenerate() {
  const locked = isBusy()
  const set = (el, v) => { if (el.value !== v) el.value = v }
  set($('#project'), S.project); set($('#text'), S.text)
  options($('#voice'), [['', L('Built-in voice', 'Hazır ses')], ...S.voices.map(v => [v.slug, v.name])], S.voiceSlug)
  options($('#lang'), S.languages.map(l => [l.code, l.name]), S.lang)
  options($('#model'), S.modelChoices.map(m => [m.key, m.name]), S.modelKey)
  for (const id of ['project', 'voice', 'lang', 'model', 'text', 'texts-button']) $(`#${id}`).disabled = locked
  $('#texts-button').innerHTML = `${icon('docs', 12)}${L('Texts', 'Metinler')}`
  $('#save-text').innerHTML = `${icon('save', 12)}${L('Save', 'Kaydet')}`
  $('#save-text').disabled = locked || !ready() || !S.text.trim() || !S.project.trim()
  $('#generate').innerHTML = `${icon('wave')}${L('Generate', 'Seslendir')}`
  $('#generate').disabled = !canGenerate()
  $('#split').innerHTML = `${icon('parts')}${L('Split into parts', 'Parçalara böl')}`
  $('#split').disabled = !canGenerate()
  renderTextNote(); renderRun()
}

function renderTextNote() {
  const words = S.text.trim() ? S.text.trim().split(/\s+/).length : 0
  const el = $('#text-note')
  el.textContent = S.textNote || (S.textStats ? Fmt.stats(S.textStats.words, S.textStats.chunks, S.textStats.minutes) : Fmt.words(words))
  el.style.color = S.textNote ? 'rgba(255,255,255,.85)' : ''
}

function runHTML(g, inline = false) {
  const pct = g.total > 0 ? g.done / g.total * 100 : 0
  const left = Fmt.remaining(g.remaining)
  return `<div class="progress"><i style="width:${pct}%"></i></div>
    <div class="run-line"><b>${g.total > 0 ? Fmt.parts(g.done, g.total) : L('Preparing', 'Hazırlanıyor')}</b>${left ? `<span>· ${left}</span>` : ''}${inline ? `<span class="log">${esc(g.line)}</span>` : ''}</div>
    ${inline ? '' : `<div class="run-line"><span class="log">${esc(g.line)}</span></div>`}`
}

function renderRun() {
  const g = S.generation
  $('#run-info').innerHTML = g ? runHTML(g) : esc(S.lastNote)
  const stopBtn = $('#stop')
  stopBtn.textContent = g && g.stopping ? L('Stopping...', 'Duruyor...') : L('Stop', 'Durdur')
  stopBtn.disabled = !g || g.stopping
  const live = $('#parts-run'); if (live && g) live.innerHTML = runHTML(g, true)
}

function renderVoices() {
  $('#new-voice').innerHTML = `${icon('plus', 12)}${L('Clone a voice', 'Ses klonla')}`
  $('#new-voice').disabled = !ready()
  const playing = slug => S.preview && S.preview.kind === 'voice' && S.preview.key === slug
  // Under each voice: its emotions. Each chip is another recording of the same person in that mood.
  const styles = v => `<div class="styles"><span>${(v.styles || []).length ? L('Emotions', 'Duygular') : L('No emotion recordings', 'Duygu kaydı yok')}</span>${(v.styles || []).map(s => {
      const on = playing(`${v.slug}#${s.key}`)
      return `<span class="chip ${on ? 'on' : ''}"><button data-act="preview-style" data-slug="${esc(v.slug)}" data-key="${esc(s.key)}"
          title="${on ? L('Stop', 'Durdur') : L(`Listen to the ${esc(s.name)} recording · ${Math.round(s.seconds || 0)} s`, `${esc(s.name)} kaydını dinle · ${Math.round(s.seconds || 0)} sn`)}">${icon(on ? 'stop' : 'play', 9)}${esc(s.name)}</button>
        <button data-act="remove-style" data-slug="${esc(v.slug)}" data-key="${esc(s.key)}" title="${L(`Delete the emotion ${esc(s.name)}`, `${esc(s.name)} duygusunu sil`)}">${icon('x', 9)}</button></span>`
    }).join('')}<button class="btn small" data-act="new-style" data-slug="${esc(v.slug)}" ${ready() ? '' : 'disabled'}
      title="${L('Add a recording of this voice read with an emotion, such as happy or sad', 'Bu sese mutlu, üzgün gibi bir duyguyla okunmuş kayıt ekle')}">${icon('plus', 11)}${L('Add emotion', 'Duygu ekle')}</button></div>`
  const rows = S.voices.map(v => `
    <div class="row entry ${S.voiceSlug === v.slug ? 'sel' : ''}" data-act="pick-voice" data-slug="${esc(v.slug)}"><div class="top">
      <span class="avatar">${icon('person', 15)}</span>
      <div class="main"><div class="title">${esc(v.name)}</div>
        <div class="sub">${esc([langName(v.lang), L(`${Math.round(v.seconds || 0)} s recording`, `${Math.round(v.seconds || 0)} sn kayıt`), v.note].filter(Boolean).join(' · '))}</div></div>
      <span class="note">${esc(String(v.created || '').slice(0, 10))}</span>
      <button class="btn square" data-act="preview-voice" data-slug="${esc(v.slug)}" title="${playing(v.slug) ? L('Stop', 'Durdur') : L('Listen to the reference recording', 'Referans kaydını dinle')}">${icon(playing(v.slug) ? 'stop' : 'play', 12)}</button>
      <button class="btn square" data-act="remove-voice" data-slug="${esc(v.slug)}" title="${L('Delete the voice', 'Sesi sil')}">${icon('trash', 13)}</button>
    </div>${styles(v)}</div>`).join('')
  const empty = S.voices.length ? '' : `<div class="empty">${icon('voices', 30)}<b>${L('No cloned voices yet', 'Henüz klonlanmış ses yok')}</b>
    <span>${L('Choose a clean 15–20 second recording of yourself, drag it here, or record with the microphone.', '15–20 saniyelik temiz bir kaydını seç, buraya sürükle ya da mikrofonla kaydet.')}</span>
    <button class="btn brand" data-act="new-voice" ${ready() ? '' : 'disabled'}>${icon('plus', 12)}${L('Clone a voice', 'Ses klonla')}</button></div>`
  $('#voices').innerHTML = `
    <div class="row ${S.voiceSlug === '' ? 'sel' : ''}" data-act="pick-voice" data-slug="">
      <span class="avatar">${icon('sparkles', 15)}</span>
      <div class="main"><div class="title">${L('Built-in voice', 'Hazır ses')}</div><div class="sub">${esc(L("The model's own voice · no clone needed", 'Modelin kendi sesi · klon gerekmez'))}</div></div>
    </div>${rows}${empty}`
}

function renderPartsHead() {
  const w = work()
  $('#parts-summary').textContent = w
    ? [L(`${Fmt.parts(w.ready, w.total)} ready`, `${w.ready} / ${w.total} parça hazır`), w.failed > 0 ? L(`${w.failed} failed`, `${w.failed} hatalı`) : '', w.seconds > 0 ? Fmt.clock(w.seconds) : ''].filter(Boolean).join(' · ') : ''
}

function renderPartsToolbar() {
  renderPartsHead()
  const box = $('#parts-toolbar')
  if (!S.works.length) { box.innerHTML = ''; return }
  const g = S.generation, w = work()
  let middle = ''
  if (g) middle = `<button class="btn" data-act="stop" ${g.stopping ? 'disabled' : ''} title="${L('Stop (Ctrl+.)', 'Durdur (Ctrl+.)')}">${g.stopping ? L('Stopping...', 'Duruyor...') : L('Stop', 'Durdur')}</button>`
  else if (missingParts().length || S.parts.some(isEdited)) middle = `<button class="btn" data-act="generate-missing" ${!ready() || isBusy() ? 'disabled' : ''}
      title="${L('Generate the parts with no audio or with changed text (Ctrl+R)', 'Sesi olmayan ve metni değişen parçaları üret (Ctrl+R)')}">${w && w.ready === 0 ? `${icon('wave', 12)}${L('Generate', 'Üret')}` : `${icon('refresh', 12)}${L('Generate missing', 'Eksikleri üret')}`}</button>`
  let below = ''
  if (g) below = `<div id="parts-run" class="run-info">${runHTML(g, true)}</div>`
  else if (w && w.merged) below = `<div class="hint">${icon('check')}<span>${L('Merged. If you change a part, you can merge again.', 'Birleştirildi. Bir parçayı değiştirirsen yeniden birleştirebilirsin.')}</span></div>`
  else if (S.lastNote) below = `<div class="hint">${icon('info')}<span>${esc(S.lastNote)}</span></div>`
  box.innerHTML = `<div class="panel"><div class="tools">
      <select class="input" id="work-select" ${g ? 'disabled' : ''} title="${esc(L("Which text's parts", 'Hangi metnin parçaları'))}">${S.works.map(x =>
        `<option value="${esc(x.id)}" ${x.id === S.workID ? 'selected' : ''}>${esc(`${x.title} · ${x.created}`)}</option>`).join('')}</select>
      <button class="btn square" data-act="remove-work" ${g || !w ? 'disabled' : ''} title="${esc(L("Delete this text's parts", 'Bu metnin parçalarını sil'))}">${icon('trash', 13)}</button>
      <span class="spacer"></span>${middle}
      <button class="btn brand" data-act="merge" ${canMerge() ? '' : 'disabled'}
        title="${canMerge() ? L('Make one audio file from the parts and add it to History (Ctrl+B)', "Parçaları tek ses dosyası yap ve Geçmiş'e ekle (Ctrl+B)") : L('Every part must be ready first', 'Önce bütün parçalar hazır olmalı')}">${icon('merge', 13)}${S.merging ? L('Merging…', 'Birleştiriliyor…') : L('Merge', 'Birleştir')}</button>
    </div>${below}</div>`
}

/// The line under a part's text: why it is not ready.
function partCap(p) {
  if (isEdited(p)) return L('The text changed. Regenerate to read it with this text.', 'Metin değişti. Yeniden üretince bu metinle okunur.')
  if (p.status === 'hata') return p.error || L('Could not be generated.', 'Üretilemedi.')
  if (p.status === 'bekliyor') return busyIndex() === p.index ? L('Generating…', 'Üretiliyor…') : L('No audio yet, waiting to be generated.', 'Sesi yok, üretilmeyi bekliyor.')
  return ''
}

function partHTML(p) {
  const edited = isEdited(p), busy = busyIndex() === p.index
  const playing = S.preview && S.preview.kind === 'part' && S.preview.key === p.index
  const cap = partCap(p)
  const state = p.status === 'hata' ? L('Could not be generated', 'Üretilemedi') : edited ? L('Text changed', 'Metni değişti') : p.status === 'hazir' ? L('Ready', 'Hazır') : L('Waiting', 'Bekliyor')
  return `<div class="row part ${esc(p.status)} ${edited ? 'edited' : ''} ${playing ? 'sel' : ''}" data-index="${p.index}">
    <span class="badge" title="${state}">${busy ? '<i class="spin"></i>' : p.index + 1}</span>
    <div class="main"><textarea rows="1" placeholder="${esc(L("The part's text", 'Parçanın metni'))}" spellcheck="false" ${isGenerating() ? 'disabled' : ''}>${esc(draft(p))}</textarea>
      <div class="cap">${esc(cap)}</div></div>
    ${stylePick(p)}
    <span class="len">${p.status === 'hazir' ? Fmt.clock(p.seconds) : '–'}</span>
    <button class="btn square" data-act="play-part" data-index="${p.index}" ${p.status === 'hazir' ? '' : 'disabled'} title="${L('Listen to this part', 'Bu parçayı dinle')}">${icon(playing ? 'pause' : 'play', 12)}</button>
    <button class="btn square" data-act="regenerate" data-index="${p.index}" ${!ready() || isBusy() ? 'disabled' : ''}
      title="${edited ? L('Regenerate with the new text', 'Yeni metinle yeniden üret') : L('Regenerate this part', 'Bu parçayı yeniden üret')}">${icon('refresh', 13)}</button>
  </div>`
}

/// Which recording of the voice reads the part: the main one or one of its emotions.
function stylePick(p) {
  const styles = workStyles()
  if (!styles.length) return ''
  const chosen = styles.some(s => s.key === p.style)
  return `<select class="style ${chosen ? 'on' : ''}" data-index="${p.index}" ${isGenerating() ? 'disabled' : ''} title="${L('Which emotion reads this part', 'Bu parça hangi duyguyla okunsun')}">
    <option value="">${L('Main voice', 'Ana ses')}</option>${styles.map(s => `<option value="${esc(s.key)}" ${s.key === p.style ? 'selected' : ''}>${esc(s.name)}</option>`).join('')}</select>`
}

function fit(ta) { ta.style.height = 'auto'; ta.style.height = `${ta.scrollHeight}px` }
function fitAll() { document.querySelectorAll('#parts textarea').forEach(fit) }

function renderParts() {
  renderPartsToolbar()
  const list = $('#parts')
  if (!S.works.length) {
    list.innerHTML = `<div class="empty">${icon('parts', 30)}<b>${L('No parts yet', 'Henüz parça yok')}</b><span>${L('When you press Generate or Split into parts, the text is split into parts that collect here. You choose an emotion for each part, listen, fix the text of a bad one and regenerate it, then merge.',
      "Seslendir'e ya da Parçalara böl'e basınca metin parçalara bölünür ve burada birikir. Her parçaya duygu seçer, dinler, hatalı olanın metnini düzeltip yeniden üretir, sonra birleştirirsin.")}</span></div>`
    return
  }
  // Keep the caret when the list is rebuilt while somebody types in a part
  const active = document.activeElement, focused = active && active.closest ? active.closest('.part') : null
  const keep = focused ? { index: focused.dataset.index, at: active.selectionStart } : null
  const top = list.scrollTop
  list.innerHTML = S.parts.map(partHTML).join('')
  list.scrollTop = top
  fitAll()
  if (keep) { const ta = $(`.part[data-index="${keep.index}"] textarea`, list); if (ta && !ta.disabled) { ta.focus(); ta.setSelectionRange(keep.at, keep.at) } }
}

function renderPartRow(index) {
  const row = $(`#parts .part[data-index="${index}"]`), p = S.parts.find(x => x.index === index)
  if (!row || !p) return
  row.outerHTML = partHTML(p)
  const ta = $(`#parts .part[data-index="${index}"] textarea`); if (ta) fit(ta)
}

function renderHistory() {
  const total = S.history.reduce((n, e) => n + (e.seconds || 0), 0)
  $('#history-summary').textContent = S.history.length ? `${Fmt.generations(S.history.length)} · ${Fmt.clock(total)}` : ''
  if (!S.history.length) {
    $('#history').innerHTML = `<div class="empty">${icon('clock', 30)}<b>${L('No generations yet', 'Henüz üretim yok')}</b><span>${L('Generate your first audio on the Generate page; here you listen to it, show it in its folder or drag it into another app.',
      'Seslendir sayfasında ilk sesini üret; burada dinler, klasörde gösterir ya da başka uygulamaya sürüklersin.')}</span></div>`
    return
  }
  const playingNow = S.player && !$('#audio').paused ? S.player.file : null
  $('#history').innerHTML = Fmt.dayGroups(S.history).map(day => {
    const closed = S.collapsed.has(day.key)
    const head = `<button class="day ${closed ? 'closed' : ''}" data-act="day" data-key="${esc(day.key)}" title="${closed ? L('Open this day', 'Bu günü aç') : L('Close this day', 'Bu günü kapat')}">${icon('chevron', 10)}
      <span>${esc(Fmt.dayTitle(day.key))}</span><small>${Fmt.generations(day.items.length)} · ${Fmt.clock(day.items.reduce((n, e) => n + (e.seconds || 0), 0))}</small></button>`
    if (closed) return head
    return head + day.items.map(e => {
      const sel = S.selectedEntry === e.file
      const details = sel ? `<div class="details"><span>${esc([langName(e.lang), modelName(e.model), Fmt.words(e.words || 0)].filter(Boolean).join(' · '))}</span><span class="spacer"></span>
        <button class="btn small" data-act="entry-text" data-file="${esc(e.file)}" ${e.text_path ? '' : 'disabled'}
          title="${e.text_path ? L('Put the text and project name on the Generate page', 'Metni ve proje adını Seslendir sayfasına koy') : esc(L("This old entry's text was not kept", 'Bu eski kaydın metni saklanmamış'))}">${icon('doc', 12)}${L('Open its text', 'Metnini aç')}</button>
        <button class="btn small" data-act="reveal" data-path="${esc(e.path)}">${icon('folder', 12)}${L('Show in folder', 'Klasörde göster')}</button>
        <button class="btn small" data-act="remove-entry" data-file="${esc(e.file)}" title="${L('Delete the generation', 'Üretimi sil')}">${icon('trash', 12)}</button></div>` : ''
      return `<div class="row entry ${sel ? 'sel' : ''}" draggable="true" data-act="pick-entry" data-file="${esc(e.file)}" data-path="${esc(e.path)}">
        <div class="top"><span class="avatar">${icon(playingNow === e.file ? 'speaker' : 'wave', 15)}</span>
          <div class="main"><div class="title">${esc(e.title || e.project || ProjectName.standard())}</div><div class="sub">${esc([e.voice || L('Built-in voice', 'Hazır ses'), e.created].join(' · '))}</div></div>
          <span class="len">${Fmt.clock(e.seconds || 0)}</span></div>${details}</div>`
    }).join('')
  }).join('')
}

function renderPlayer() {
  const box = $('#player'), p = S.player, a = $('#audio')
  box.hidden = !p || S.page === 'settings'
  if (!p) return
  if (box.dataset.file !== p.file) {
    box.dataset.file = p.file
    box.innerHTML = `<button class="playbtn" data-act="toggle-play" id="playbtn"></button>
      <div class="mid"><div class="line"><span>${esc(p.title)}</span><span class="time" id="playtime"></span></div><input type="range" id="seek" min="0" max="1000" value="0"></div>
      <button class="btn square" data-act="reveal" data-path="${esc(p.path)}" title="${L('Show in folder', 'Klasörde göster')}">${icon('folder', 14)}</button>`
  }
  const btn = $('#playbtn')
  btn.innerHTML = icon(a.paused ? 'play' : 'pause', 15)
  btn.title = a.paused ? L('Play (Space)', 'Oynat (Boşluk)') : L('Pause (Space)', 'Duraklat (Boşluk)')
  renderTime()
}

let seeking = false
function renderTime() {
  const a = $('#audio'), seek = $('#seek'), time = $('#playtime')
  if (!seek || !time) return
  const dur = Number.isFinite(a.duration) ? a.duration : 0
  const now = seeking ? seek.value / 1000 * dur : a.currentTime
  if (!seeking) seek.value = dur > 0 ? Math.round(now / dur * 1000) : 0
  seek.style.setProperty('--p', `${seek.value / 10}%`)
  time.textContent = `${Fmt.clock(now)} / ${Fmt.clock(dur)}`
}

function slider(key, title, note, min, max, step, show) {
  const v = S.settings[key]
  return `<div class="set"><div class="what"><b>${title}</b>${note ? `<small>${note}</small>` : ''}</div>
    <input type="range" data-set="${key}" min="${min}" max="${max}" step="${step}" value="${v}" style="--p:${(v - min) / (max - min) * 100}%">
    <span class="value" data-value="${key}">${show(v)}</span></div>`
}
const SHOW = {
  exaggeration: v => Fmt.decimal(v, 2), cfg: v => Fmt.decimal(v, 2), temperature: v => Fmt.decimal(v, 2),
  max_chars: v => `${v} ${L('characters', 'karakter')}`, pause_sentence: v => `${v} ms`, pause_para: v => `${v} ms`, pause_long: v => `${Fmt.integer(v)} ms`,
}

function renderSettings() {
  $('#settings-tabs').innerHTML = TABS.map(([id, title, sym]) => `<button class="${S.tab === id ? 'on' : ''}" data-act="tab" data-tab="${id}">${icon(sym, 12)}${title()}</button>`).join('')
  const box = $('#settings'), s = S.settings
  const row = (title, right, note) => `<div class="set"><div class="what"><b>${title}</b>${note ? `<small>${note}</small>` : ''}</div>${right}</div>`
  const pathRow = (title, p) => row(title, `<span class="path">&lrm;${esc(p || '—')}</span><button class="btn square" data-act="reveal" data-path="${esc(p || '')}" title="${L('Show in folder', 'Klasörde göster')}">${icon('folder', 13)}</button>`)
  if (S.tab === 'general') {
    box.innerHTML = `<div class="panel">
        ${row(L('Version', 'Sürüm'), `<span class="value">${esc(S.info.version || '—')}</span>`)}
        ${row(L('Voice engine', 'Ses motoru'), `<span class="value">${esc(S.engineVersion || '—')}</span>`)}
        ${row(L('Device', 'Cihaz'), `<span class="value" style="min-width:0">${esc(S.deviceName || '—')}</span>`)}
      </div><div class="panel">
        ${pathRow(L('Data folder', 'Veri klasörü'), S.info.paths.data)}${pathRow(L('Models', 'Modeller'), S.info.paths.models)}${pathRow(L('Engine log', 'Motor günlüğü'), S.info.paths.log)}
      </div><div class="panel">
        ${row(L('Language', 'Dil'), `<select class="input" id="app-lang">${Lang.all.map(l =>
          `<option value="${l}" ${l === Lang.current ? 'selected' : ''}>${Lang.names[l]}</option>`).join('')}</select>`, L('The language of the app.', 'Uygulamanın dili.'))}
      </div><div class="panel">
        ${row(L('Import from an old folder', 'Eski klasörden içe aktar'), `<span class="note">${esc(S.importing ? L('Importing…', 'Aktarılıyor…') : S.importNote)}</span>
          <button class="btn" data-act="import" ${S.importing || !ready() || isBusy() ? 'disabled' : ''}>${L('Choose folder…', 'Klasör seç…')}</button>`,
          L('Choose another Missing Sound (Ses Stüdyosu) folder; voices, texts and generations are copied here. Nothing existing is overwritten.',
            'Başka bir Missing Sound (Ses Stüdyosu) klasörünü seç; sesler, metinler ve üretimler buraya kopyalanır. Var olanların üzerine yazılmaz.'))}
      </div>`
  } else if (S.tab === 'generation') {
    box.innerHTML = `<div class="panel">
        ${slider('exaggeration', L('Emotion strength', 'Duygu yoğunluğu'), L('A higher value reads with more feeling. No effect on the Turbo model.', 'Yüksek değer daha coşkulu okur. Turbo modelde etkisiz.'), 0.25, 2, 0.05, SHOW.exaggeration)}
        ${slider('cfg', L('Tempo', 'Tempo'), L('A lower value is slower and more careful, a higher value flows more.', 'Düşük değer daha yavaş ve özenli, yüksek değer daha akıcı.'), 0, 1, 0.05, SHOW.cfg)}
        ${slider('temperature', L('Variety', 'Çeşitlilik'), L('A lower value sounds alike each time, a higher value is livelier and more varied.', 'Düşük değer her seferinde benzer, yüksek değer daha canlı ve değişken.'), 0.05, 2, 0.05, SHOW.temperature)}
        ${row(L('Seed', 'Seed'), `<input class="input num" id="seed" inputmode="numeric" value="${s.seed}">`, L('0 gives a different result each time; a fixed number gives the same result.', '0 her seferinde farklı sonuç; sabit bir sayı aynı sonucu verir.'))}
      </div><div class="panel">
        ${slider('max_chars', L('Part length', 'Parça uzunluğu'), L('The text is split into parts of this length.', 'Metin bu uzunlukta parçalara bölünür.'), 100, 500, 10, SHOW.max_chars)}
        ${slider('pause_sentence', L('Between sentences', 'Cümle arası'), '', 0, 1000, 10, SHOW.pause_sentence)}
        ${slider('pause_para', L('Between paragraphs', 'Paragraf arası'), '', 0, 2000, 10, SHOW.pause_para)}
        ${slider('pause_long', L('Long pause', 'Uzun duraklama'), L('A double blank line and a [beat] line.', 'Çift boş satır ve [beat] satırı.'), 0, 4000, 50, SHOW.pause_long)}
        ${row(L('Skip # headings', '# başlıklarını okuma'), `<input type="checkbox" class="toggle" data-toggle="skip_headings" ${s.skip_headings ? 'checked' : ''}>`, L('Lines that start with # are not read.', '# ile başlayan satırlar seslendirilmez.'))}
        ${row(L('Merge when finished', 'Bitince kendiliğinden birleştir'), `<input type="checkbox" class="toggle" data-toggle="auto_merge" ${s.auto_merge ? 'checked' : ''}>`,
          L('When off, parts wait on the Parts page; you listen, fix them, then press Merge.', "Kapalıyken parçalar Parçalar sayfasında bekler; dinleyip düzelttikten sonra Birleştir'e basarsın."))}
      </div><div class="footer"><span>${L('Settings apply to the next generation.', 'Ayarlar bir sonraki seslendirmede kullanılır.')}</span><span class="spacer"></span><button class="btn" data-act="reset-settings">${L('Defaults', 'Varsayılanlar')}</button></div>`
  } else if (S.tab === 'models') {
    const d = S.download
    const rows = S.models.map(m => {
      const mine = d && d.kind === m.kind
      const state = mine && d.running ? [`${L('Downloading', 'İniyor')} · ${amount(d.downloaded, d.total)}`, d.speed ? Fmt.speed(d.speed) : ''].filter(Boolean).join(' · ')
        : m.downloaded ? `${L('Downloaded', 'İndirildi')} · ${Fmt.size(m.bytes_on_disk)}`
        : m.bytes_on_disk > 0 ? `${L('Incomplete', 'Yarım kaldı')} · ${amount(m.bytes_on_disk, m.approx_bytes)}` : `${L('Not downloaded · about', 'İndirilmedi · yaklaşık')} ${Fmt.size(m.approx_bytes)}`
      const button = mine && d.running ? `<button class="btn" data-act="download-stop">${L('Stop', 'Durdur')}</button>`
        : m.downloaded ? '' : `<button class="btn" data-act="download-model" data-kind="${esc(m.kind)}" ${!ready() || isBusy() ? 'disabled' : ''}>${m.bytes_on_disk > 0 || (mine && d.stopped) ? L('Resume', 'Sürdür') : L('Download', 'İndir')}</button>`
      return `<div class="set"><span style="color:${m.downloaded ? '#34c759' : 'var(--dim)'}">${icon(m.downloaded ? 'check' : 'download', 18)}</span>
        <div class="what"><b>${esc(m.name)}</b><small>${esc(state)}</small></div>${button}</div>`
    }).join('')
    box.innerHTML = `<div class="panel">${rows || `<span class="note">${L('Models are listed here once the voice engine is ready.', 'Ses motoru hazır olunca modeller burada listelenir.')}</span>`}</div>
      <div class="footer"><span>${L('Models are downloaded once; after that, generating works offline. A download that stops keeps its finished files.', 'Modeller bir kez indirilir; sonra seslendirme internetsiz çalışır. Yarım kalan indirmede tamamlanan dosyalar korunur.')}</span></div>`
  } else {
    const u = S.update, notes = releaseNotes(u.notes)
    const state = { idle: L('Not checked yet', 'Henüz denetlenmedi'), checking: L('Checking…', 'Denetleniyor…'), current: L('Missing Sound is up to date', 'Missing Sound güncel'),
                    available: L(`New version ready: ${u.version}`, `Yeni sürüm hazır: ${u.version}`),
                    downloading: `${L('Downloading', 'İndiriliyor')} · ${Fmt.percent((u.percent || 0) / 100)}${u.speed ? ` · ${Fmt.speed(u.speed)}` : ''}`,
                    installing: L('Installing, the app will reopen…', 'Kuruluyor, uygulama yeniden açılacak…'), error: u.error }[u.state] || ''
    const busy = ['checking', 'downloading', 'installing'].includes(u.state)
    box.innerHTML = `<div class="panel">
        ${row(L('Installed version', 'Kurulu sürüm'), `<span class="value">${esc(S.info.version || '—')}</span>`)}
        ${row(L('Status', 'Durum'), `<span class="note" style="white-space:normal;text-align:right;${u.state === 'error' ? 'color:#ff8078' : ''}">${esc(state)}</span>`)}
        ${u.state === 'available' && notes ? `<div class="notes">${esc(notes)}</div>` : ''}
        <div class="footer"><span>${L('Updates come from the releases on GitHub; they are checked at every launch and every six hours.', "Güncellemeler GitHub'daki yayınlardan gelir; her açılışta ve altı saatte bir denetlenir.")}</span><span class="spacer"></span>
          ${u.state === 'available' ? `<button class="btn brand" data-act="update-install">${L('Update', 'Güncelle')}</button>` : `<button class="btn" data-act="update-check" ${busy ? 'disabled' : ''}>${L('Check now', 'Şimdi denetle')}</button>`}</div>
      </div>`
  }
}

function renderOverlay() {
  const box = $('#overlay'), d = S.download, f = S.voiceForm, u = S.update
  let html = ''
  if (S.alert) {
    html = `<div class="card"><h3>${esc(S.alert.title)}</h3><p style="user-select:text">${esc(S.alert.text)}</p>
      <div class="actions"><button class="btn brand" data-act="alert-ok" id="alert-ok">${L('OK', 'Tamam')}</button></div></div>`
  } else if (f) {
    const r = f.rec
    const source = f.source === 'file'
      ? `<div class="field"><span class="label">${L('Recording file', 'Kayıt dosyası')}</span><div class="filebox ${f.path ? 'has' : ''}">${icon(f.path ? 'check' : 'wave', 15)}
          <span>${esc(f.path ? f.path.split(/[\\/]/).pop() : L('Choose a wav, mp3 or flac, or drag it here', 'wav, mp3 ya da flac seç veya buraya sürükle'))}</span><button class="btn small" data-act="vf-choose">${L('Choose file…', 'Dosya seç…')}</button></div></div>`
      : `<div class="field"><span class="label">${L('Microphone recording', 'Mikrofon kaydı')}</span><div class="filebox ${f.path ? 'has' : ''}" style="border-style:solid">
          <button class="recbtn" data-act="vf-record" title="${r.state === 'recording' ? L('Finish recording', 'Kaydı bitir') : L('Start recording', 'Kayda başla')}">${icon(r.state === 'recording' ? 'stop' : 'mic', 18)}</button>
          <div style="flex:1;min-width:0;display:flex;flex-direction:column;gap:6px"><span id="rec-status">${esc(recStatus(r))}</span><div class="meter"><i id="rec-meter"></i></div></div></div>
          ${r.state === 'denied' ? `<p>${esc(L('No microphone permission. Allow desktop apps in Windows Settings > Privacy & security > Microphone.', 'Mikrofon izni yok. Windows Ayarlar > Gizlilik ve güvenlik > Mikrofon bölümünden masaüstü uygulamalarına izin ver.'))}</p>` : ''}</div>`
    const so = f.styleOf
    html = `<div class="card" id="voice-card" style="width:480px"><h3>${so ? `${L('Add emotion', 'Duygu ekle')} · ${esc(so.name)}` : L('Clone a voice', 'Ses klonla')}</h3>
      <label class="field"><span class="label">${so ? L('Emotion', 'Duygu') : L('Name', 'Ad')}</span><input class="input" id="vf-name" placeholder="${so ? L('For example: Happy', 'Örneğin: Mutlu') : L('For example: My voice', 'Örneğin: Benim sesim')}" value="${esc(f.name)}" spellcheck="false"></label>
      ${so ? `<div class="suggest">${S.styleSuggestions.map(n => `<button class="btn small" data-act="vf-suggest" data-name="${esc(n)}">${esc(n)}</button>`).join('')}</div>` : ''}
      <div class="seg"><button class="${f.source === 'file' ? 'on' : ''}" data-act="vf-source" data-source="file">${icon('doc', 12)}${L('From file', 'Dosyadan')}</button>
        <button class="${f.source === 'mic' ? 'on' : ''}" data-act="vf-source" data-source="mic">${icon('mic', 12)}${L('From microphone', 'Mikrofonla')}</button></div>
      ${source}
      ${so ? '' : `<div class="grid2"><label class="field"><span class="label">${L('Language', 'Dil')}</span><select class="input" id="vf-lang">${S.languages.map(l =>
          `<option value="${esc(l.code)}" ${l.code === f.lang ? 'selected' : ''}>${esc(l.name)}</option>`).join('')}</select></label>
        <label class="field"><span class="label">${L('Note', 'Not')}</span><input class="input" id="vf-note" placeholder="${L('Optional', 'İsteğe bağlı')}" value="${esc(f.note)}"></label></div>`}
      <div class="hint">${icon('bulb')}<span>${so
        ? L('Tip: have the same person read for 15–20 seconds with this emotion. When you choose this emotion for a part on Parts, that part is cloned from this recording; the others are read with the main recording.',
            "İpucu: aynı kişi bu duyguyla 15–20 saniye okusun. Parçalar'da bir parçaya bu duyguyu seçince o parça bu kayıttan klonlanır; seçmediklerin ana kayıtla okunur.")
        : L('Tip: 15–20 seconds, in a quiet room, one person speaking; no music or echo. A recording under 6 seconds is not accepted; one over 40 seconds is cut.',
            'İpucu: 15–20 saniye, sessiz bir odada, tek kişi konuşsun; müzik ve yankı olmasın. 6 saniyeden kısa kayıt kabul edilmez, 40 saniyeden uzunu kesilir.')}</span></div>
      ${f.error ? `<div class="error">${icon('alert')}<span>${esc(f.error)}</span></div>` : ''}
      <div class="actions">${f.saving ? `<i class="spin"></i><span class="note">${L('Processing the recording…', 'Kayıt işleniyor…')}</span><span class="spacer"></span>` : ''}
        <button class="btn" data-act="vf-cancel">${L('Cancel', 'Vazgeç')}</button><button class="btn brand" data-act="vf-save" ${f.saving ? 'disabled' : ''}>${L('Save', 'Kaydet')}</button></div></div>`
  } else if (d && !d.started) {
    html = `<div class="card"><div class="headrow"><span class="avatar on">${icon('download', 18)}</span><div><h3>${L('Download the model?', 'Model indirilsin mi?')}</h3>
        <p>${esc(d.name)} · ${L('about', 'yaklaşık')} ${Fmt.size(d.total)}</p></div></div>
      <p>${L('This model is not on your computer. It is downloaded once; after that, generating works offline.', 'Bu model bilgisayarında yok. Bir kez indirilir; sonra üretim internetsiz çalışır.')}${d.downloaded > 0
        ? ` ${L(`${Fmt.size(d.downloaded)} was downloaded earlier; it continues from there.`, `Daha önce ${Fmt.size(d.downloaded)} inmiş; kaldığı yerden sürer.`)}` : ''}</p>
      ${d.thenGenerate || d.thenJob ? `<p>${L('Generation starts by itself when the download finishes.', 'İndirme bitince seslendirme kendiliğinden başlar.')}</p>` : ''}
      <div class="actions"><button class="btn" data-act="download-close">${L('Cancel', 'Vazgeç')}</button>
        <button class="btn brand" data-act="download-start">${d.downloaded > 0 ? L('Resume', 'Sürdür') : L('Download', 'İndir')}</button></div></div>`
  } else if (S.updatePopup && u.state === 'available') {
    const notes = releaseNotes(u.notes)
    html = `<div class="card"><div class="headrow"><span class="avatar on">${icon('refresh', 18)}</span><div><h3>${L('New version', 'Yeni sürüm')}: ${esc(u.version)}</h3>
        <p>${L('Installed version', 'Kurulu sürüm')} ${esc(S.info.version)}</p></div></div>
      ${notes ? `<div class="notes">${esc(notes)}</div>` : ''}
      <p>${isBusy() ? L('Update when the running job finishes; installing reopens the app.', 'Süren iş bitince güncelle; kurulum uygulamayı yeniden açar.')
                    : L('It is downloaded and installed, and the app reopens by itself.', 'İndirilir, kurulur ve uygulama kendiliğinden yeniden açılır.')}</p>
      <div class="actions"><button class="btn" data-act="update-later">${L('Later', 'Sonra')}</button><button class="btn brand" data-act="update-install" ${isBusy() ? 'disabled' : ''}>${L('Update', 'Güncelle')}</button></div></div>`
  }
  // The voice form is rebuilt only on clicks; its fields keep what was typed (state mirrors every keystroke)
  box.hidden = !html
  box.innerHTML = html
  if (S.alert) $('#alert-ok').focus()
}

// MARK: Actions

const ACTIONS = {
  page: d => { S.page = d.page; renderSidebar(); renderPage(); renderPlayer(); if (d.page === 'parts') renderParts() },
  tab: d => { S.tab = d.tab; renderSettings() },
  'retry-setup': () => { S.setup = newSetup(); S.failure = ''; S.phase = 'starting'; renderAll(); studio.launch() },
  generate, stop, merge, split,
  'generate-missing': generateMissing,
  'new-style': d => { const v = S.voices.find(x => x.slug === d.slug); if (v) openVoiceForm(null, v) },
  'preview-style': d => { const v = S.voices.find(x => x.slug === d.slug), s = v && (v.styles || []).find(x => x.key === d.key); if (s) preview('voice', `${v.slug}#${s.key}`, s.path) },
  'remove-style': d => removeStyle(d.slug, d.key),
  'vf-suggest': d => { if (S.voiceForm) { S.voiceForm.name = d.name; renderOverlay() } },
  'texts-menu': () => toggleTextsMenu(),
  'load-text': d => { closeTextsMenu(); loadText(d.name) },
  'remove-text': d => { closeTextsMenu(); removeText(d.name) },
  'open-text-file': () => { closeTextsMenu(); openTextFile() },
  'save-text': saveText,
  'new-voice': () => openVoiceForm(),
  'pick-voice': d => { S.voiceSlug = d.slug; store.set('voice', d.slug); renderVoices(); renderGenerate() },
  'preview-voice': d => { const v = S.voices.find(x => x.slug === d.slug); if (v) preview('voice', v.slug, v.path) },
  'remove-voice': d => removeVoice(d.slug),
  'vf-source': d => { const f = S.voiceForm; if (!f || f.source === d.source) return; Rec.cancel(); f.source = d.source; f.path = ''; f.error = null; f.rec = { state: 'idle', seconds: 0 }; renderOverlay() },
  'vf-choose': async () => { const p = await studio.chooseFile('audio'); if (p) setVoiceFile(p) },
  'vf-record': () => (S.voiceForm && S.voiceForm.rec.state === 'recording' ? Rec.stop() : Rec.start()),
  'vf-cancel': closeVoiceForm,
  'vf-save': saveVoice,
  'play-part': d => { const p = S.parts.find(x => x.index === Number(d.index)); if (p && p.path) preview('part', p.index, p.path) },
  regenerate: d => regenerate(Number(d.index)),
  'remove-work': removeWork,
  day: d => { if (S.collapsed.has(d.key)) S.collapsed.delete(d.key); else S.collapsed.add(d.key); store.set('collapsed', [...S.collapsed]); renderHistory() },
  'pick-entry': d => select(d.file),
  'entry-text': d => openEntryText(d.file),
  'remove-entry': d => removeEntry(d.file),
  reveal: d => { if (d.path) studio.reveal(d.path) },
  'toggle-play': togglePlay,
  'download-model': d => { const m = S.models.find(x => x.kind === d.kind); if (m && !isBusy()) openDownload(m, false, true) },
  'download-start': startDownload,
  'download-stop': () => { if (isDownloading()) call('job.stop').catch(() => {}) },
  'download-close': () => { if (!isDownloading()) { S.download = null; renderAll() } },
  import: importFolder,
  'reset-settings': () => { S.settings = { ...DEFAULTS }; saveSettingsSoon(); renderSettings() },
  'update-row': updateRowAction,
  'update-check': () => studio.checkUpdates(),
  'update-install': () => { if (isBusy()) return; S.updatePopup = false; studio.installUpdate(); renderOverlay() },
  'update-later': () => { S.updatePopup = false; renderOverlay() },
  'alert-ok': () => { S.alert = null; renderOverlay() },
}

function setVoiceFile(file) {
  const f = S.voiceForm
  if (!f) return
  f.source = 'file'; f.path = file; f.error = null
  if (!f.name.trim() && !f.styleOf) f.name = Fmt.suggestedVoiceName(file)
  renderOverlay()
}

function toggleTextsMenu() {
  const m = $('#texts-menu')
  if (!m.hidden) return closeTextsMenu()
  const list = S.texts.length
    ? `<div class="title">${L('Saved texts', 'Kayıtlı metinler')}</div>${S.texts.map(n => `<div class="item" data-act="load-text" data-name="${esc(n)}"><span>${esc(n)}</span>
        <button class="iconbtn" data-act="remove-text" data-name="${esc(n)}" title="${L('Delete', 'Sil')}">${icon('trash', 12)}</button></div>`).join('')}`
    : `<div class="title">${L('No saved texts', 'Kayıtlı metin yok')}</div>`
  m.innerHTML = `${list}<hr><div class="item" data-act="open-text-file"><span>${L('Open from File…', 'Dosyadan Aç…')}</span></div>`
  m.hidden = false
}
function closeTextsMenu() { $('#texts-menu').hidden = true }

function menu(name) {
  if (S.phase === 'setup' || S.phase === 'failed') return
  if (name.startsWith('page-')) return ACTIONS.page({ page: name.slice(5) })
  const map = {
    'new-voice': () => openVoiceForm(), 'open-text': () => openTextFile(), 'save-text': saveText,
    settings: () => ACTIONS.page({ page: 'settings' }), 'check-updates': () => { S.tab = 'update'; ACTIONS.page({ page: 'settings' }); renderSettings(); studio.checkUpdates() },
    generate, stop, merge, split, 'generate-missing': generateMissing, play: togglePlay,
  }
  if (map[name] && !S.alert) map[name]()
}

const AUDIO_FILE = /\.(wav|mp3|flac|ogg|m4a)$/i
const TEXT_FILE = /\.(txt|md|markdown)$/i

function wire() {
  document.addEventListener('click', e => {
    if (!e.target.closest('.menu-anchor')) closeTextsMenu()
    const el = e.target.closest('[data-act]')
    if (!el || el.disabled) return
    // A button inside a clickable row acts alone
    const act = ACTIONS[el.dataset.act]
    if (act) act(el.dataset)
  })
  document.addEventListener('dblclick', e => {
    const entry = e.target.closest('.entry'), voice = e.target.closest('#voices .row[data-slug]')
    if (e.target.closest('button')) return
    if (entry) { select(entry.dataset.file); togglePlay() }
    else if (voice && voice.dataset.slug) ACTIONS['preview-voice'](voice.dataset)
  })
  $('#project').addEventListener('input', e => { S.project = e.target.value; $('#save-text').disabled = isBusy() || !ready() || !S.text.trim() || !S.project.trim() })
  $('#text').addEventListener('input', e => { S.text = e.target.value; S.textStats = null; renderTextNote(); statsSoon()
    $('#generate').disabled = $('#split').disabled = !canGenerate(); $('#save-text').disabled = isBusy() || !ready() || !S.text.trim() || !S.project.trim() })
  $('#voice').addEventListener('change', e => { S.voiceSlug = e.target.value; store.set('voice', S.voiceSlug); renderVoices() })
  $('#lang').addEventListener('change', e => { S.lang = e.target.value; store.set('lang', S.lang) })
  $('#model').addEventListener('change', e => { S.modelKey = e.target.value; store.set('model', S.modelKey) })

  // Parts: typing keeps a draft; Enter saves it
  $('#parts').addEventListener('input', e => {
    const row = e.target.closest('.part'); if (!row) return
    const index = Number(row.dataset.index), p = S.parts.find(x => x.index === index)
    S.drafts[index] = e.target.value
    fit(e.target)
    const edited = isEdited(p)
    row.classList.toggle('edited', edited)
    $('.cap', row).textContent = partCap(p)
    renderPartsToolbar()
  })
  $('#parts').addEventListener('keydown', async e => {
    if (e.key !== 'Enter' || e.shiftKey || !e.target.closest('.part')) return
    e.preventDefault()
    const index = Number(e.target.closest('.part').dataset.index)
    e.target.blur()
    if (await saveDraft(index)) { renderParts(); renderSidebar() }
  })
  $('#parts').addEventListener('change', e => { if (e.target.matches('select.style')) setStyle(Number(e.target.dataset.index), e.target.value) })
  $('#parts-toolbar').addEventListener('change', e => { if (e.target.id === 'work-select') { stopPreview(); openWork(e.target.value) } })

  // Settings
  $('#settings').addEventListener('input', e => {
    const key = e.target.dataset.set
    if (key) {
      const v = Number(e.target.value)
      S.settings[key] = v
      e.target.style.setProperty('--p', `${(v - e.target.min) / (e.target.max - e.target.min) * 100}%`)
      $(`[data-value="${key}"]`).textContent = SHOW[key](v)
      saveSettingsSoon()
    } else if (e.target.id === 'seed') {
      const n = parseInt(e.target.value.replace(/\D/g, ''), 10)
      S.settings.seed = Number.isFinite(n) ? Math.min(n, 2147483647) : 0
      saveSettingsSoon()
    }
  })
  $('#settings').addEventListener('change', e => {
    if (e.target.dataset.toggle) { S.settings[e.target.dataset.toggle] = e.target.checked; saveSettingsSoon() }
    if (e.target.id === 'seed') e.target.value = S.settings.seed
    if (e.target.id === 'app-lang') setLanguage(e.target.value)
  })

  // Voice form fields mirror into state
  $('#overlay').addEventListener('input', e => {
    const f = S.voiceForm; if (!f) return
    if (e.target.id === 'vf-name') f.name = e.target.value
    if (e.target.id === 'vf-note') f.note = e.target.value
    if (e.target.id === 'vf-lang') f.lang = e.target.value
  })

  // Player
  const a = $('#audio')
  for (const ev of ['play', 'pause', 'ended']) a.addEventListener(ev, () => { renderPlayer(); if (S.page === 'history') renderHistory() })
  for (const ev of ['timeupdate', 'loadedmetadata', 'durationchange']) a.addEventListener(ev, renderTime)
  $('#player').addEventListener('input', e => { if (e.target.id === 'seek') { seeking = true; renderTime() } })
  $('#player').addEventListener('change', e => {
    if (e.target.id !== 'seek') return
    if (Number.isFinite(a.duration)) a.currentTime = e.target.value / 1000 * a.duration
    seeking = false; renderTime()
  })

  document.addEventListener('keydown', e => {
    if (e.key === 'Escape') {
      if (S.alert) return ACTIONS['alert-ok']()
      if (S.voiceForm && !S.voiceForm.saving) return closeVoiceForm()
      if (S.download && !S.download.started) return ACTIONS['download-close']()
      if (S.updatePopup) return ACTIONS['update-later']()
      closeTextsMenu()
    }
    if (e.key === 'Enter' && S.voiceForm && e.target.tagName === 'INPUT' && !S.alert) saveVoice()
    const typing = /^(INPUT|TEXTAREA|SELECT|BUTTON)$/.test(e.target.tagName)
    if (e.key === ' ' && !typing && S.player && !S.voiceForm && !S.alert && !e.ctrlKey && !e.metaKey) { e.preventDefault(); togglePlay() }
    if (e.key === 'Delete' && !typing && S.page === 'history' && S.selectedEntry) removeEntry(S.selectedEntry)
  })

  // Files dropped on the window: a text on Generate, a recording on My Voices or the voice form
  let depth = 0
  const zone = () => (S.voiceForm ? $('#voice-card') : S.page === 'generate' ? $('#editor') : S.page === 'voices' ? $('#page-voices') : null)
  const clear = () => { depth = 0; document.querySelectorAll('.dropping').forEach(el => el.classList.remove('dropping')) }
  document.addEventListener('dragenter', e => { if (!e.dataTransfer.types.includes('Files')) return; depth += 1; const z = zone(); if (z && !isBusy()) z.classList.add('dropping') })
  document.addEventListener('dragleave', () => { depth -= 1; if (depth <= 0) clear() })
  document.addEventListener('dragover', e => { if (e.dataTransfer.types.includes('Files')) e.preventDefault() })
  document.addEventListener('drop', e => {
    e.preventDefault(); clear()
    const file = e.dataTransfer.files[0]
    if (!file || S.alert) return
    const p = studio.pathOf(file)
    if (S.voiceForm) { if (AUDIO_FILE.test(p)) setVoiceFile(p) }
    else if (S.page === 'generate' && TEXT_FILE.test(p)) openTextFile(p)
    else if (S.page === 'voices' && AUDIO_FILE.test(p)) openVoiceForm(p)
  })
  // Dragging a generation out gives other apps the WAV itself
  $('#history').addEventListener('dragstart', e => { const row = e.target.closest('.entry'); if (!row) return; e.preventDefault(); studio.drag(row.dataset.path) })
  window.addEventListener('resize', () => { if (S.page === 'parts') fitAll() })
}

// MARK: Page screenshots (APP_SHOTS)

async function shots() {
  const settle = () => new Promise(r => requestAnimationFrame(() => requestAnimationFrame(() => setTimeout(r, 180))))
  const base = () => Object.assign(S, {
    phase: 'ready', status: 'ready', namesFromEngine: true, page: 'generate', tab: 'general', generation: null, download: null, voiceForm: null,
    alert: null, lastNote: '', drafts: {}, selectedEntry: null, updatePopup: false, update: { ...S.update, state: 'current' }, setup: newSetup(),
  }, sampleState())
  const running = () => ({ line: L('[4/6] generating', '[4/6] üretiliyor') + ' · It was too small for the open sea…', done: 3, total: 6, remaining: 40, stopping: false, work: 'w1', parts: [3, 5], finished: new Set() })
  const scenes = {
    'generate-idle': () => {},
    'generate-running': () => { S.generation = running() },
    voices: () => { S.page = 'voices' },
    'voices-empty': () => { S.page = 'voices'; S.voices = []; S.voiceSlug = '' },
    'voice-form': () => { S.page = 'voices'; S.voiceForm = { name: 'Benim sesim', lang: 'tr', note: '', source: 'mic', path: '', error: null, saving: false, rec: { state: 'recording', seconds: 8 } } },
    'parts-list': () => { S.page = 'parts'; S.drafts = { 1: 'Every morning he climbed the iron stairs and wrote a single line in the logbook.' }; S.lastNote = L('1 part could not be generated. Regenerate the red ones on Parts.', "1 parça üretilemedi. Parçalar'da kırmızı olanları yeniden üret.") },
    'parts-running': () => { S.page = 'parts'; S.generation = running() },
    'parts-split': () => { S.page = 'parts'; S.parts = S.parts.map(p => ({ ...p, status: 'bekliyor', seconds: 0, path: '', error: '' })); Object.assign(S.works[0], { ready: 0, failed: 0, seconds: 0 })
      S.lastNote = L("Split into parts, nothing generated yet. Choose each part's emotion, then press Generate.", "Parçalara bölündü, henüz üretilmedi. Her parçanın duygusunu seç, sonra Üret'e bas.") },
    'voice-style-form': () => { S.page = 'voices'; S.voiceForm = { name: L('Happy', 'Mutlu'), lang: 'en', note: '', source: 'file', path: 'C:\\ornek\\mutlu_okuma.wav', error: null, saving: false, rec: { state: 'idle', seconds: 0 }, styleOf: { slug: 'anlatici', name: 'Anlatıcı' } } },
    'parts-empty': () => { S.page = 'parts'; S.works = []; S.parts = []; S.workID = null },
    history: () => { S.page = 'history'; S.selectedEntry = 'a.wav'; S.player = { file: 'a.wav', title: 'The lighthouse keeper', path: 'C:\\ornek\\a.wav' } },
    'history-empty': () => { S.page = 'history'; S.history = []; S.player = null },
    'settings-general': () => { S.page = 'settings'; S.player = null },
    'settings-generation': () => { S.page = 'settings'; S.tab = 'generation' },
    'settings-models': () => { S.page = 'settings'; S.tab = 'models'; S.download = { kind: 'turbo', name: S.models[1].name, downloaded: 1.800e9, total: 4.000e9, running: true, started: true, stopped: false, error: null, thenGenerate: false, speed: 11.400e6, remaining: 193 } },
    'settings-update': () => { S.page = 'settings'; S.tab = 'update'; S.update = { state: 'available', version: '0.3.0', notes: sampleNotes(), percent: 0, speed: 0, error: '' } },
    'download-confirm': () => { S.download = { kind: 'cokdilli', name: S.models[2].name, downloaded: 0, total: 3.200e9, running: false, started: false, stopped: false, error: null, thenGenerate: true, speed: null, remaining: null } },
    'update-available': () => { S.update = { state: 'available', version: '0.3.0', notes: sampleNotes(), percent: 0, speed: 0, error: '' }; S.updatePopup = true },
    setup: () => { S.phase = 'setup'; for (const m of [['uv', 'done', 'uv 0.9'], ['python', 'done', 'Python 3.11'], ['venv', 'done', ''], ['deps', 'start', '']]) applySetup(S.setup, { step: m[0], status: m[1], message: m[2] })
      applySetup(S.setup, { step: 'deps', status: 'log', message: L('Downloading: torch (2.4 GB)', 'İniyor: torch (2,4 GB)') }) },
    failed: () => { S.phase = 'failed'; const log = 'C:\\Users\\sen\\AppData\\Roaming\\SesStudyosu\\logs\\engine.log'
      S.failure = L(`The voice engine stopped twice (exit code 1). Details: ${log}`, `Ses motoru iki kez kapandı (çıkış kodu 1). Ayrıntılar: ${log}`) },
  }
  for (const [name, prepare] of Object.entries(scenes)) {
    base(); prepare(); $('#player').dataset.file = ''
    renderAll()
    await settle()
    await studio.shot(name)
  }
  studio.shotsDone()
}

boot()
