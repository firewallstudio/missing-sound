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
const PAGES = [['generate', 'Seslendir', 'wave'], ['voices', 'Seslerim', 'voices'], ['parts', 'Parçalar', 'parts'], ['history', 'Geçmiş', 'clock']]
const TABS = [['general', 'Genel', 'gear'], ['generation', 'Üretim', 'sliders'], ['models', 'Modeller', 'chip'], ['update', 'Güncelleme', 'refresh']]
const MODEL_NAMES = { standart: 'Standart', turbo: 'Turbo', cokdilli: 'Çok dilli' }

const S = {
  phase: 'starting', failure: '', setup: newSetup(), info: { version: '', paths: {}, platform: '' },
  page: 'generate', tab: 'general', statusLine: 'Ses motoru başlatılıyor…', engineVersion: '', deviceName: '',
  languages: [{ code: 'en', name: 'İngilizce' }, { code: 'tr', name: 'Türkçe' }], modelChoices: [{ key: 'otomatik', name: 'Otomatik' }],
  voices: [], history: [], models: [], texts: [], works: [], workID: null, parts: [], drafts: {},
  styleSuggestions: ['Mutlu', 'Üzgün', 'Kızgın', 'Heyecanlı', 'Sakin', 'Fısıltı'],
  project: 'Seslendirme', voiceSlug: store.get('voice', ''), lang: store.get('lang', 'en'), modelKey: store.get('model', 'otomatik'),
  text: '', textStats: '', textNote: '', lastNote: '', settings: { ...DEFAULTS },
  generation: null, download: null, voiceForm: null, alert: null, merging: false,
  selectedEntry: null, player: null, preview: null, collapsed: new Set(store.get('collapsed', [])),
  update: { state: 'idle', version: '', notes: '', percent: 0, speed: 0, error: '' }, updatePopup: false,
  importing: false, importNote: '',
}
const eta = new ETA()
const rate = new TransferRate()
eta.reset()

const call = (method, params) => studio.call(method, params)
const say = e => (e && e.kind === 'user' ? e.message : `Beklenmeyen hata: ${(e && e.message) || e}`)
const ready = () => S.phase === 'ready'
const isGenerating = () => !!S.generation
const isDownloading = () => !!(S.download && S.download.running)
const isBusy = () => isGenerating() || isDownloading()
const work = () => S.works.find(w => w.id === S.workID) || null
const langName = code => (S.languages.find(l => l.code === code) || {}).name || String(code || '').toUpperCase()

// MARK: Launch and data

async function boot() {
  S.info = await studio.info()
  S.update = S.info.update ? { ...S.info.update, notes: turkishNotes(S.info.update.notes) } : S.update
  studio.onPhase(onPhase)
  studio.onSetup(msg => { applySetup(S.setup, msg); if (!S.setup.skipped && msg.status === 'start') S.phase = S.phase === 'ready' ? 'ready' : 'setup'; renderPhase() })
  studio.onEvent(({ name, body }) => handle(name, body || {}))
  studio.onMenu(menu)
  studio.onUpdate(u => {
    const fresh = u.state === 'available' && S.update.state !== 'available'
    S.update = { ...u, notes: turkishNotes(u.notes) }
    if (fresh) S.updatePopup = true
    renderSidebar(); renderOverlay(); if (S.page === 'settings' && S.tab === 'update') renderSettings()
  })
  wire()
  renderAll()
  if (S.info.shots) return shots()
  studio.launch()
  if (S.info.selftest) selfTest()
}

function onPhase(p) {
  if (p.phase === 'setup') { S.phase = 'setup'; S.statusLine = 'Çalışma ortamı kuruluyor…' }
  if (p.phase === 'starting') { if (S.phase !== 'setup') S.phase = 'starting'; S.statusLine = 'Ses motoru başlatılıyor…' }
  if (p.phase === 'failed') { S.phase = 'failed'; S.failure = p.message; S.generation = null; S.statusLine = 'Ses motoru çalışmıyor' }
  if (p.phase === 'ready') { S.phase = 'ready'; S.engineVersion = p.engineVersion || ''; S.statusLine = 'Ses motoru hazır'; engineReady() }
  renderAll()
}

async function engineReady() {
  S.generation = null
  if (S.download) S.download.running = false
  await reloadAll()
  renderAll()
  try {   // loads torch: a few seconds
    const r = await call('ping')
    S.deviceName = r.device_name || ''; S.engineVersion = r.engine_version || S.engineVersion
    S.statusLine = S.deviceName ? `Hazır · ${S.deviceName}` : 'Ses motoru hazır'
    renderSidebar(); if (S.page === 'settings') renderSettings()
  } catch {}
}

async function reloadAll() {
  const get = async (method, fallback) => { try { return await call(method) } catch { return fallback } }
  const o = await get('options', null)
  if (o) { S.languages = o.languages || S.languages; S.modelChoices = o.models || S.modelChoices; S.styleSuggestions = o.styles || S.styleSuggestions }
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
      if (b.entry) {   // "Bitince kendiliğinden birleştir" is on: straight to Geçmiş
        notify('Seslendirme bitti', `${b.entry.title} · ${Fmt.clock(b.entry.seconds)}`)
        Promise.all([reload('history'), reload('works')]).then(() => { show(b.entry); renderAll() })
      } else {
        S.page = 'parts'
        S.lastNote = b.failed > 0
          ? `${b.failed} parça üretilemedi. Parçalar'da kırmızı olanları yeniden üret.`
          : `${Fmt.parts(b.ready || 0, b.total || 0)} hazır. Dinle, gerekirse düzelt, sonra Birleştir.`
        notify('Parçalar hazır', `${(S.works.find(w => w.id === id) || {}).title || 'Seslendirme'} · ${Fmt.parts(b.ready || 0, b.total || 0)}`)
        reload('works').then(() => openWork(id || S.workID)).then(renderAll)
      }
      renderAll()
      break
    }
    case 'generate.stopped': {
      const id = g ? g.work : ''
      S.generation = null
      S.lastNote = `Durduruldu: ${Fmt.parts(b.done || 0, b.total || 0)} hazır. Parçalar'da kalanları üretebilirsin.`
      reload('works').then(() => (id ? openWork(id) : null)).then(renderAll)
      renderAll()
      break
    }
    case 'generate.error':
      S.generation = null
      showAlert('Seslendirme yapılamadı', b.kind === 'user' ? b.message : `Beklenmeyen hata: ${b.message || 'Bilinmeyen hata'}`)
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
      if (S.download) Object.assign(S.download, { running: false, speed: null, error: b.message || 'İndirme başarısız.' })
      reload('models').then(renderAll)
      break
    case 'engine.exited':
      S.statusLine = 'Ses motoru kapandı, yeniden başlatılıyor…'
      S.generation = null
      renderAll()
      break
    case 'engine.restarted':
      S.statusLine = 'Ses motoru hazır'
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
function newJob() { return { text: S.text, project: S.project.trim() || 'Seslendirme', voice: S.voiceSlug, lang: S.lang, model: S.modelKey } }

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
  S.generation = { line: 'Başlatılıyor…', done: 0, total: 0, remaining: null, stopping: false, work: job.work || '', parts: job.parts || [], finished: new Set() }
  renderAll()
  try {
    await call('generate.start', { ...S.settings, ...job })
  } catch (e) {
    S.generation = null
    showAlert('Seslendirme yapılamadı', say(e))
    renderAll()
  }
}

/// "Parçalara böl": the text becomes a work with no audio yet; emotions are chosen on Parçalar, then "Üret".
async function split() {
  if (!canGenerate()) return
  try {
    const w = await call('works.create', { ...S.settings, ...newJob() })
    await reload('works')
    await openWork(w.id, false)
    S.page = 'parts'
    S.lastNote = workStyles().length
      ? "Parçalara bölündü, henüz üretilmedi. Her parçanın duygusunu seç, sonra Üret'e bas."
      : "Parçalara bölündü, henüz üretilmedi. Metinleri düzelt, sonra Üret'e bas. Duygu seçmek için Seslerim'de sesin altına duygu kaydı ekle."
  } catch (e) { showAlert('Parçalara bölünemedi', say(e)) }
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
  if (d.speed == null) return 'Hız ölçülüyor…'
  if (d.speed < 1000) return 'Bağlantı bekleniyor…'
  return [Fmt.speed(d.speed), Fmt.remaining(d.remaining)].filter(Boolean).join(' · ')
}
const amount = (done, total) => `${Fmt.size(done)} / ${Fmt.size(total)}`

// MARK: Texts

async function loadText(name) {
  try { const r = await call('texts.load', { name }); S.text = r.text || ''; S.project = r.name || name; flash(`“${name}” açıldı`) }
  catch (e) { showAlert('Metin açılamadı', say(e)) }
  renderGenerate(); statsSoon()
}

async function saveText() {
  if (!ready() || isBusy() || !S.text.trim() || !S.project.trim()) return
  try { await call('texts.save', { name: S.project.trim(), text: S.text }); await reload('texts'); flash(`“${S.project.trim()}” kaydedildi`) }
  catch (e) { showAlert('Metin kaydedilemedi', say(e)) }
  renderGenerate()
}

async function removeText(name) {
  if (!(await studio.confirm({ message: `“${name}” silinsin mi?`, detail: 'Kayıtlı metin silinir. Bu geri alınamaz.' }))) return
  try { await call('texts.remove', { name }); await reload('texts') } catch (e) { showAlert('Metin silinemedi', say(e)) }
  renderGenerate()
}

async function openTextFile(file) {
  if (isBusy()) return
  const chosen = file || await studio.chooseFile('text')
  if (!chosen) return
  try { const r = await studio.readText(chosen); S.text = r.text; S.project = r.name; flash(`${r.file} yüklendi`) }
  catch (e) { showAlert('Dosya açılamadı', String(e.message || e).replace(/^Error invoking remote method '[^']+': (Error: )?/, '')) }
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
    if (!S.text.trim() || !ready()) { S.textStats = ''; return renderTextNote() }
    try {
      const r = await call('text.stats', { text: S.text, max_chars: S.settings.max_chars, skip_headings: S.settings.skip_headings })
      S.textStats = Fmt.stats(r.words, r.chunks, r.minutes)
    } catch {}
    renderTextNote()
  }, 400)
}

// MARK: Voices

/// "Ses klonla"; with `styleOf` (a voice) the same window adds an emotion recording to that voice.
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
  if (!f.name.trim()) { f.error = f.styleOf ? 'Duyguya bir isim ver (örneğin Mutlu).' : 'Sese bir isim ver.'; return renderOverlay() }
  if (!f.path) { f.error = f.source === 'file' ? 'Bir kayıt dosyası seç.' : 'Önce mikrofonla kayıt yap.'; return renderOverlay() }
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
  if (!(await studio.confirm({ message: `“${v.name}” silinsin mi?`, detail: "Referans kaydı ve duygu kayıtları silinir. Bu sesle yapılmış üretimler Geçmiş'te kalır." }))) return
  try { await call('voices.remove', { slug }); if (S.voiceSlug === slug) { S.voiceSlug = ''; store.set('voice', '') } await reload('voices') }
  catch (e) { showAlert('Ses silinemedi', say(e)) }
  renderAll()
}

async function removeStyle(slug, key) {
  const v = S.voices.find(x => x.slug === slug), s = v && (v.styles || []).find(x => x.key === key)
  if (!s) return
  if (!(await studio.confirm({ message: `“${s.name}” duygusu silinsin mi?`,
        detail: `“${v.name}” sesinin bu duygu kaydı silinir. Bu duyguyu seçtiğin parçalar ana kayıtla okunur.` }))) return
  if (S.preview && S.preview.key === `${slug}#${key}`) stopPreview()
  try { await call('voices.remove_style', { slug, style: key }); await reload('voices') } catch (e) { showAlert('Duygu silinemedi', say(e)) }
  renderAll()
}

/// Microphone recording for "Ses klonla": raw samples to a 16-bit WAV the engine reads.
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
      try { f.path = await studio.saveRecording(encodeWav(this.chunks, rateHz)) } catch (e) { f.error = `Kayıt saklanamadı: ${e.message || e}` }
      if (!f.name.trim() && !f.styleOf) f.name = 'Benim sesim'
    }
    this.chunks = []
    renderOverlay()
  },
}

function recStatus(r) {
  if (r.state === 'idle') return 'Başlamak için mikrofona bas'
  if (r.state === 'asking') return 'Mikrofon izni bekleniyor…'
  if (r.state === 'denied') return 'İzin yok'
  if (r.state === 'recording') return r.seconds >= 6 ? `Kaydediliyor · ${Fmt.clock(r.seconds)} · bitirmek için dur` : `En az ${Math.ceil(6 - r.seconds)} sn daha`
  return r.seconds >= 6 ? `Kayıt hazır · ${Fmt.clock(r.seconds)}` : 'Kayıt çok kısa, en az 6 sn'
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
  } catch (e) { showAlert('Duygu değiştirilemedi', say(e)) }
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
  } catch (e) { showAlert('Metin değiştirilemedi', say(e)); return false }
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
  } catch (e) { showAlert('Birleştirilemedi', say(e)) }
  S.merging = false
  renderAll()
}

async function removeWork() {
  const w = work()
  if (!w || isGenerating()) return
  if (!(await studio.confirm({ message: `“${w.title}” parçaları silinsin mi?`,
        detail: "Bu metnin üretilmiş parçaları silinir. Geçmiş'teki birleştirilmiş sesler kalır. Bu geri alınamaz." }))) return
  try { await call('works.remove', { id: w.id }); stopPreview(); await reload('works'); await openWork((S.works[0] || {}).id, false) }
  catch (e) { showAlert('Parçalar silinemedi', say(e)) }
  renderAll()
}

// MARK: History and playing

/// Selects a new entry on Geçmiş and puts it in the player.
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
    S.player = { file, title: e.title || e.project || 'Seslendirme', path: e.path }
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
  if (!(await studio.confirm({ message: `“${e.title}” silinsin mi?`, detail: 'Ses dosyası ve metni silinir. Bu geri alınamaz.' }))) return
  if (S.player && S.player.file === file) { const a = $('#audio'); a.pause(); a.removeAttribute('src'); a.load(); S.player = null }
  if (S.selectedEntry === file) S.selectedEntry = null
  try { await call('history.remove', { file }); await reload('history') } catch (err) { showAlert('Üretim silinemedi', say(err)) }
  renderAll()
}

async function openEntryText(file) {
  const e = S.history.find(x => x.file === file)
  if (!e || isBusy()) return
  try { const r = await call('history.text', { file }); S.text = r.text || ''; S.project = e.project || e.title || 'Seslendirme'; S.page = 'generate'; flash('Metin Geçmiş’ten açıldı') }
  catch (err) { showAlert('Metin açılamadı', say(err)) }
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
      <h2>Missing Sound hazırlanıyor</h2>
      <p>İlk açılışta ses motorunun paketleri indirilir. Bağlantı hızına göre birkaç dakika sürer; başka bir şey kurman gerekmez.</p>
      <div class="panel steps">${SETUP_STEPS.map(([id, title]) => {
        const state = s.states[id] || 'waiting'
        const mark = state === 'running' ? '<i class="spin"></i>' : state === 'done' ? icon('check', 16).replace('<circle cx="12" cy="12" r="9"/>', '') : state === 'failed' ? icon('x', 10) : ''
        const sub = state === 'running' ? (s.lastLog || s.messages[id] || '') : state === 'waiting' ? '' : (s.messages[id] || '')
        return `<div class="step ${state}"><span class="mark">${mark}</span><div><b>${title}</b><small>${esc(sub)}</small></div></div>`
      }).join('')}</div>
      ${s.error ? `<div class="error">${icon('alert')}<span>${esc(s.error.message)}</span></div><button class="btn brand" data-act="retry-setup">Tekrar dene</button>` : ''}`
  }
  if (S.phase === 'failed') {
    $('#failed').innerHTML = `<span style="color:var(--red)">${icon('alert', 36)}</span><h2>Ses motoru çalışmıyor</h2><p>${esc(S.failure)}</p>
      <button class="btn brand" data-act="retry-setup">Yeniden başlat</button>`
  }
}

function renderSidebar() {
  const w = work(), u = S.update, d = S.download
  const nav = PAGES.map(([id, title, sym]) => {
    let trail = ''
    if (id === 'generate' && isGenerating()) trail = '<span class="trail"><i class="spin mini" style="display:block"></i></span>'
    if (id === 'parts' && w && !w.merged && w.total > 0) trail = `<span class="trail">${w.ready}/${w.total}</span>`
    return `<button class="nav ${S.page === id ? 'on' : ''}" data-act="page" data-page="${id}">${icon(sym)}<span>${title}</span>${trail}</button>`
  }).join('')
  let panels = ''
  if (u.state === 'downloading' || u.state === 'installing') {
    panels += `<div class="transfer"><div class="thead">${icon('download')}<span class="name">${u.state === 'installing' ? 'Güncelleme kuruluyor' : `Sürüm ${esc(u.version)} iniyor`}</span></div>
      <div class="progress" style="margin-top:8px"><i style="width:${Math.round(u.percent || 0)}%"></i></div>
      <div class="sub">%${Math.floor(u.percent || 0)}${u.speed ? ` · ${Fmt.speed(u.speed)}` : ''}</div></div>`
  }
  if (d && d.started) {
    const pct = d.total > 0 ? Math.min(100, d.downloaded / d.total * 100) : 0
    panels += `<div class="transfer"><div class="thead">${icon('download')}<span class="name">${esc(d.running ? d.name : d.error ? 'İndirme kesildi' : 'İndirme durdu')}</span>
      ${d.running ? `<button class="iconbtn" data-act="download-stop" title="İndirmeyi durdur">${icon('pause', 10)}</button>`
                  : `<button class="iconbtn" data-act="download-start" title="İndirmeyi sürdür">${icon('play', 10)}</button><button class="iconbtn" data-act="download-close" title="Kapat">${icon('x', 10)}</button>`}</div>
      <div class="progress" style="margin-top:8px"><i style="width:${pct}%"></i></div>
      <div class="sub">${amount(d.downloaded, d.total)} · %${Math.floor(pct)}</div>
      <div class="sub">${esc(d.error || (d.running ? liveDownload(d) : 'Sürdürünce kaldığı yerden devam eder'))}</div></div>`
  }
  const updateTrail = u.state === 'available' ? `<span class="trail pill">Yeni ${esc(u.version)}</span>`
    : u.state === 'checking' ? '<span class="trail"><i class="spin mini" style="display:block"></i></span>'
    : `<span class="trail">${esc(S.info.version)}</span>`
  $('#sidebar').innerHTML = `
    <div class="brand-row"><span class="brand-mark">${icon('wave', 13)}</span>Missing Sound</div>
    ${nav}<span class="spacer"></span>${panels}
    <button class="nav ${S.page === 'settings' ? 'on' : ''}" data-act="page" data-page="settings" title="Ayarlar (Ctrl+,)">${icon('gear')}<span>Ayarlar</span><span class="trail">Ctrl+,</span></button>
    <button class="nav" data-act="update-row" title="${u.state === 'available' ? 'Yeni sürümü göster' : 'Güncellemeleri denetle'}">${icon('refresh')}<span>Güncelleme</span>${updateTrail}</button>
    <div class="status" title="${S.engineVersion ? `Ses motoru ${esc(S.engineVersion)}` : ''}"><i class="dot ${ready() ? 'ok' : ''}"></i><span>${esc(S.statusLine)}</span></div>`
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
  options($('#voice'), [['', 'Hazır ses'], ...S.voices.map(v => [v.slug, v.name])], S.voiceSlug)
  options($('#lang'), S.languages.map(l => [l.code, l.name]), S.lang)
  options($('#model'), S.modelChoices.map(m => [m.key, m.name]), S.modelKey)
  for (const id of ['project', 'voice', 'lang', 'model', 'text', 'texts-button']) $(`#${id}`).disabled = locked
  $('#texts-button').innerHTML = `${icon('docs', 12)}Metinler`
  $('#save-text').innerHTML = `${icon('save', 12)}Kaydet`
  $('#save-text').disabled = locked || !ready() || !S.text.trim() || !S.project.trim()
  $('#generate').innerHTML = `${icon('wave')}Seslendir`
  $('#generate').disabled = !canGenerate()
  $('#split').innerHTML = `${icon('parts')}Parçalara böl`
  $('#split').disabled = !canGenerate()
  renderTextNote(); renderRun()
}

function renderTextNote() {
  const words = S.text.trim() ? S.text.trim().split(/\s+/).length : 0
  const el = $('#text-note')
  el.textContent = S.textNote || S.textStats || `${words} kelime`
  el.style.color = S.textNote ? 'rgba(255,255,255,.85)' : ''
}

function runHTML(g, inline = false) {
  const pct = g.total > 0 ? g.done / g.total * 100 : 0
  const left = Fmt.remaining(g.remaining)
  return `<div class="progress"><i style="width:${pct}%"></i></div>
    <div class="run-line"><b>${g.total > 0 ? Fmt.parts(g.done, g.total) : 'Hazırlanıyor'}</b>${left ? `<span>· ${left}</span>` : ''}${inline ? `<span class="log">${esc(g.line)}</span>` : ''}</div>
    ${inline ? '' : `<div class="run-line"><span class="log">${esc(g.line)}</span></div>`}`
}

function renderRun() {
  const g = S.generation
  $('#run-info').innerHTML = g ? runHTML(g) : esc(S.lastNote)
  const stopBtn = $('#stop')
  stopBtn.textContent = g && g.stopping ? 'Duruyor...' : 'Durdur'
  stopBtn.disabled = !g || g.stopping
  const live = $('#parts-run'); if (live && g) live.innerHTML = runHTML(g, true)
}

function renderVoices() {
  $('#new-voice').innerHTML = `${icon('plus', 12)}Ses klonla`
  $('#new-voice').disabled = !ready()
  const playing = slug => S.preview && S.preview.kind === 'voice' && S.preview.key === slug
  // Under each voice: its emotions. Each chip is another recording of the same person in that mood.
  const styles = v => `<div class="styles"><span>${(v.styles || []).length ? 'Duygular' : 'Duygu kaydı yok'}</span>${(v.styles || []).map(s => {
      const on = playing(`${v.slug}#${s.key}`)
      return `<span class="chip ${on ? 'on' : ''}"><button data-act="preview-style" data-slug="${esc(v.slug)}" data-key="${esc(s.key)}"
          title="${on ? 'Durdur' : `${esc(s.name)} kaydını dinle · ${Math.round(s.seconds || 0)} sn`}">${icon(on ? 'stop' : 'play', 9)}${esc(s.name)}</button>
        <button data-act="remove-style" data-slug="${esc(v.slug)}" data-key="${esc(s.key)}" title="${esc(s.name)} duygusunu sil">${icon('x', 9)}</button></span>`
    }).join('')}<button class="btn small" data-act="new-style" data-slug="${esc(v.slug)}" ${ready() ? '' : 'disabled'}
      title="Bu sese mutlu, üzgün gibi bir duyguyla okunmuş kayıt ekle">${icon('plus', 11)}Duygu ekle</button></div>`
  const rows = S.voices.map(v => `
    <div class="row entry ${S.voiceSlug === v.slug ? 'sel' : ''}" data-act="pick-voice" data-slug="${esc(v.slug)}"><div class="top">
      <span class="avatar">${icon('person', 15)}</span>
      <div class="main"><div class="title">${esc(v.name)}</div>
        <div class="sub">${esc([langName(v.lang), `${Math.round(v.seconds || 0)} sn kayıt`, v.note].filter(Boolean).join(' · '))}</div></div>
      <span class="note">${esc(String(v.created || '').slice(0, 10))}</span>
      <button class="btn square" data-act="preview-voice" data-slug="${esc(v.slug)}" title="${playing(v.slug) ? 'Durdur' : 'Referans kaydını dinle'}">${icon(playing(v.slug) ? 'stop' : 'play', 12)}</button>
      <button class="btn square" data-act="remove-voice" data-slug="${esc(v.slug)}" title="Sesi sil">${icon('trash', 13)}</button>
    </div>${styles(v)}</div>`).join('')
  const empty = S.voices.length ? '' : `<div class="empty">${icon('voices', 30)}<b>Henüz klonlanmış ses yok</b>
    <span>15–20 saniyelik temiz bir kaydını seç, buraya sürükle ya da mikrofonla kaydet.</span>
    <button class="btn brand" data-act="new-voice" ${ready() ? '' : 'disabled'}>${icon('plus', 12)}Ses klonla</button></div>`
  $('#voices').innerHTML = `
    <div class="row ${S.voiceSlug === '' ? 'sel' : ''}" data-act="pick-voice" data-slug="">
      <span class="avatar">${icon('sparkles', 15)}</span>
      <div class="main"><div class="title">Hazır ses</div><div class="sub">Modelin kendi sesi · klon gerekmez</div></div>
    </div>${rows}${empty}`
}

function renderPartsHead() {
  const w = work()
  $('#parts-summary').textContent = w
    ? [`${w.ready} / ${w.total} parça hazır`, w.failed > 0 ? `${w.failed} hatalı` : '', w.seconds > 0 ? Fmt.clock(w.seconds) : ''].filter(Boolean).join(' · ') : ''
}

function renderPartsToolbar() {
  renderPartsHead()
  const box = $('#parts-toolbar')
  if (!S.works.length) { box.innerHTML = ''; return }
  const g = S.generation, w = work()
  let middle = ''
  if (g) middle = `<button class="btn" data-act="stop" ${g.stopping ? 'disabled' : ''} title="Durdur (Ctrl+.)">${g.stopping ? 'Duruyor...' : 'Durdur'}</button>`
  else if (missingParts().length || S.parts.some(isEdited)) middle = `<button class="btn" data-act="generate-missing" ${!ready() || isBusy() ? 'disabled' : ''}
      title="Sesi olmayan ve metni değişen parçaları üret (Ctrl+R)">${w && w.ready === 0 ? `${icon('wave', 12)}Üret` : `${icon('refresh', 12)}Eksikleri üret`}</button>`
  let below = ''
  if (g) below = `<div id="parts-run" class="run-info">${runHTML(g, true)}</div>`
  else if (w && w.merged) below = `<div class="hint">${icon('check')}<span>Birleştirildi. Bir parçayı değiştirirsen yeniden birleştirebilirsin.</span></div>`
  else if (S.lastNote) below = `<div class="hint">${icon('info')}<span>${esc(S.lastNote)}</span></div>`
  box.innerHTML = `<div class="panel"><div class="tools">
      <select class="input" id="work-select" ${g ? 'disabled' : ''} title="Hangi metnin parçaları">${S.works.map(x =>
        `<option value="${esc(x.id)}" ${x.id === S.workID ? 'selected' : ''}>${esc(`${x.title} · ${x.created}`)}</option>`).join('')}</select>
      <button class="btn square" data-act="remove-work" ${g || !w ? 'disabled' : ''} title="Bu metnin parçalarını sil">${icon('trash', 13)}</button>
      <span class="spacer"></span>${middle}
      <button class="btn brand" data-act="merge" ${canMerge() ? '' : 'disabled'}
        title="${canMerge() ? "Parçaları tek ses dosyası yap ve Geçmiş'e ekle (Ctrl+B)" : 'Önce bütün parçalar hazır olmalı'}">${icon('merge', 13)}${S.merging ? 'Birleştiriliyor…' : 'Birleştir'}</button>
    </div>${below}</div>`
}

function partHTML(p) {
  const edited = isEdited(p), busy = busyIndex() === p.index
  const playing = S.preview && S.preview.kind === 'part' && S.preview.key === p.index
  const cap = edited ? 'Metin değişti. Yeniden üretince bu metinle okunur.'
    : p.status === 'hata' ? (p.error || 'Üretilemedi.')
    : p.status === 'bekliyor' ? (busy ? 'Üretiliyor…' : 'Sesi yok, üretilmeyi bekliyor.') : ''
  const state = p.status === 'hata' ? 'Üretilemedi' : edited ? 'Metni değişti' : p.status === 'hazir' ? 'Hazır' : 'Bekliyor'
  return `<div class="row part ${esc(p.status)} ${edited ? 'edited' : ''} ${playing ? 'sel' : ''}" data-index="${p.index}">
    <span class="badge" title="${state}">${busy ? '<i class="spin"></i>' : p.index + 1}</span>
    <div class="main"><textarea rows="1" placeholder="Parçanın metni" spellcheck="false" ${isGenerating() ? 'disabled' : ''}>${esc(draft(p))}</textarea>
      <div class="cap">${esc(cap)}</div></div>
    ${stylePick(p)}
    <span class="len">${p.status === 'hazir' ? Fmt.clock(p.seconds) : '–'}</span>
    <button class="btn square" data-act="play-part" data-index="${p.index}" ${p.status === 'hazir' ? '' : 'disabled'} title="Bu parçayı dinle">${icon(playing ? 'pause' : 'play', 12)}</button>
    <button class="btn square" data-act="regenerate" data-index="${p.index}" ${!ready() || isBusy() ? 'disabled' : ''}
      title="${edited ? 'Yeni metinle yeniden üret' : 'Bu parçayı yeniden üret'}">${icon('refresh', 13)}</button>
  </div>`
}

/// Which recording of the voice reads the part: the main one or one of its emotions.
function stylePick(p) {
  const styles = workStyles()
  if (!styles.length) return ''
  const chosen = styles.some(s => s.key === p.style)
  return `<select class="style ${chosen ? 'on' : ''}" data-index="${p.index}" ${isGenerating() ? 'disabled' : ''} title="Bu parça hangi duyguyla okunsun">
    <option value="">Ana ses</option>${styles.map(s => `<option value="${esc(s.key)}" ${s.key === p.style ? 'selected' : ''}>${esc(s.name)}</option>`).join('')}</select>`
}

function fit(ta) { ta.style.height = 'auto'; ta.style.height = `${ta.scrollHeight}px` }
function fitAll() { document.querySelectorAll('#parts textarea').forEach(fit) }

function renderParts() {
  renderPartsToolbar()
  const list = $('#parts')
  if (!S.works.length) {
    list.innerHTML = `<div class="empty">${icon('parts', 30)}<b>Henüz parça yok</b><span>Seslendir'e ya da Parçalara böl'e basınca metin parçalara bölünür ve burada birikir. Her parçaya duygu seçer, dinler, hatalı olanın metnini düzeltip yeniden üretir, sonra birleştirirsin.</span></div>`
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
  $('#history-summary').textContent = S.history.length ? `${S.history.length} üretim · ${Fmt.clock(total)}` : ''
  if (!S.history.length) {
    $('#history').innerHTML = `<div class="empty">${icon('clock', 30)}<b>Henüz üretim yok</b><span>Seslendir sayfasında ilk sesini üret; burada dinler, klasörde gösterir ya da başka uygulamaya sürüklersin.</span></div>`
    return
  }
  const playingNow = S.player && !$('#audio').paused ? S.player.file : null
  $('#history').innerHTML = Fmt.dayGroups(S.history).map(day => {
    const closed = S.collapsed.has(day.key)
    const head = `<button class="day ${closed ? 'closed' : ''}" data-act="day" data-key="${esc(day.key)}" title="${closed ? 'Bu günü aç' : 'Bu günü kapat'}">${icon('chevron', 10)}
      <span>${esc(Fmt.dayTitle(day.key))}</span><small>${day.items.length} üretim · ${Fmt.clock(day.items.reduce((n, e) => n + (e.seconds || 0), 0))}</small></button>`
    if (closed) return head
    return head + day.items.map(e => {
      const sel = S.selectedEntry === e.file
      const details = sel ? `<div class="details"><span>${esc([langName(e.lang), MODEL_NAMES[e.model] || e.model, `${e.words || 0} kelime`].filter(Boolean).join(' · '))}</span><span class="spacer"></span>
        <button class="btn small" data-act="entry-text" data-file="${esc(e.file)}" ${e.text_path ? '' : 'disabled'}
          title="${e.text_path ? 'Metni ve proje adını Seslendir sayfasına koy' : 'Bu eski kaydın metni saklanmamış'}">${icon('doc', 12)}Metnini aç</button>
        <button class="btn small" data-act="reveal" data-path="${esc(e.path)}">${icon('folder', 12)}Klasörde göster</button>
        <button class="btn small" data-act="remove-entry" data-file="${esc(e.file)}" title="Üretimi sil">${icon('trash', 12)}</button></div>` : ''
      return `<div class="row entry ${sel ? 'sel' : ''}" draggable="true" data-act="pick-entry" data-file="${esc(e.file)}" data-path="${esc(e.path)}">
        <div class="top"><span class="avatar">${icon(playingNow === e.file ? 'speaker' : 'wave', 15)}</span>
          <div class="main"><div class="title">${esc(e.title || e.project || 'Seslendirme')}</div><div class="sub">${esc([e.voice || 'Hazır ses', e.created].join(' · '))}</div></div>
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
      <button class="btn square" data-act="reveal" data-path="${esc(p.path)}" title="Klasörde göster">${icon('folder', 14)}</button>`
  }
  const btn = $('#playbtn')
  btn.innerHTML = icon(a.paused ? 'play' : 'pause', 15)
  btn.title = a.paused ? 'Oynat (Boşluk)' : 'Duraklat (Boşluk)'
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
  max_chars: v => `${v} karakter`, pause_sentence: v => `${v} ms`, pause_para: v => `${v} ms`, pause_long: v => `${v.toLocaleString('tr')} ms`,
}

function renderSettings() {
  $('#settings-tabs').innerHTML = TABS.map(([id, title, sym]) => `<button class="${S.tab === id ? 'on' : ''}" data-act="tab" data-tab="${id}">${icon(sym, 12)}${title}</button>`).join('')
  const box = $('#settings'), s = S.settings
  const row = (title, right, note) => `<div class="set"><div class="what"><b>${title}</b>${note ? `<small>${note}</small>` : ''}</div>${right}</div>`
  const pathRow = (title, p) => row(title, `<span class="path">&lrm;${esc(p || '—')}</span><button class="btn square" data-act="reveal" data-path="${esc(p || '')}" title="Klasörde göster">${icon('folder', 13)}</button>`)
  if (S.tab === 'general') {
    box.innerHTML = `<div class="panel">
        ${row('Sürüm', `<span class="value">${esc(S.info.version || '—')}</span>`)}
        ${row('Ses motoru', `<span class="value">${esc(S.engineVersion || '—')}</span>`)}
        ${row('Cihaz', `<span class="value" style="min-width:0">${esc(S.deviceName || '—')}</span>`)}
      </div><div class="panel">
        ${pathRow('Veri klasörü', S.info.paths.data)}${pathRow('Modeller', S.info.paths.models)}${pathRow('Motor günlüğü', S.info.paths.log)}
      </div><div class="panel">
        ${row('Eski klasörden içe aktar', `<span class="note">${esc(S.importing ? 'Aktarılıyor…' : S.importNote)}</span>
          <button class="btn" data-act="import" ${S.importing || !ready() || isBusy() ? 'disabled' : ''}>Klasör seç…</button>`,
          'Başka bir Missing Sound (Ses Stüdyosu) klasörünü seç; sesler, metinler ve üretimler buraya kopyalanır. Var olanların üzerine yazılmaz.')}
      </div>`
  } else if (S.tab === 'generation') {
    box.innerHTML = `<div class="panel">
        ${slider('exaggeration', 'Duygu yoğunluğu', 'Yüksek değer daha coşkulu okur. Turbo modelde etkisiz.', 0.25, 2, 0.05, SHOW.exaggeration)}
        ${slider('cfg', 'Tempo', 'Düşük değer daha yavaş ve özenli, yüksek değer daha akıcı.', 0, 1, 0.05, SHOW.cfg)}
        ${slider('temperature', 'Çeşitlilik', 'Düşük değer her seferinde benzer, yüksek değer daha canlı ve değişken.', 0.05, 2, 0.05, SHOW.temperature)}
        ${row('Seed', `<input class="input num" id="seed" inputmode="numeric" value="${s.seed}">`, '0 her seferinde farklı sonuç; sabit bir sayı aynı sonucu verir.')}
      </div><div class="panel">
        ${slider('max_chars', 'Parça uzunluğu', 'Metin bu uzunlukta parçalara bölünür.', 100, 500, 10, SHOW.max_chars)}
        ${slider('pause_sentence', 'Cümle arası', '', 0, 1000, 10, SHOW.pause_sentence)}
        ${slider('pause_para', 'Paragraf arası', '', 0, 2000, 10, SHOW.pause_para)}
        ${slider('pause_long', 'Uzun duraklama', 'Çift boş satır ve [beat] satırı.', 0, 4000, 50, SHOW.pause_long)}
        ${row('# başlıklarını okuma', `<input type="checkbox" class="toggle" data-toggle="skip_headings" ${s.skip_headings ? 'checked' : ''}>`, '# ile başlayan satırlar seslendirilmez.')}
        ${row('Bitince kendiliğinden birleştir', `<input type="checkbox" class="toggle" data-toggle="auto_merge" ${s.auto_merge ? 'checked' : ''}>`,
          "Kapalıyken parçalar Parçalar sayfasında bekler; dinleyip düzelttikten sonra Birleştir'e basarsın.")}
      </div><div class="footer"><span>Ayarlar bir sonraki seslendirmede kullanılır.</span><span class="spacer"></span><button class="btn" data-act="reset-settings">Varsayılanlar</button></div>`
  } else if (S.tab === 'models') {
    const d = S.download
    const rows = S.models.map(m => {
      const mine = d && d.kind === m.kind
      const state = mine && d.running ? [`İniyor · ${amount(d.downloaded, d.total)}`, d.speed ? Fmt.speed(d.speed) : ''].filter(Boolean).join(' · ')
        : m.downloaded ? `İndirildi · ${Fmt.size(m.bytes_on_disk)}`
        : m.bytes_on_disk > 0 ? `Yarım kaldı · ${amount(m.bytes_on_disk, m.approx_bytes)}` : `İndirilmedi · yaklaşık ${Fmt.size(m.approx_bytes)}`
      const button = mine && d.running ? '<button class="btn" data-act="download-stop">Durdur</button>'
        : m.downloaded ? '' : `<button class="btn" data-act="download-model" data-kind="${esc(m.kind)}" ${!ready() || isBusy() ? 'disabled' : ''}>${m.bytes_on_disk > 0 || (mine && d.stopped) ? 'Sürdür' : 'İndir'}</button>`
      return `<div class="set"><span style="color:${m.downloaded ? '#34c759' : 'var(--dim)'}">${icon(m.downloaded ? 'check' : 'download', 18)}</span>
        <div class="what"><b>${esc(m.name)}</b><small>${esc(state)}</small></div>${button}</div>`
    }).join('')
    box.innerHTML = `<div class="panel">${rows || '<span class="note">Ses motoru hazır olunca modeller burada listelenir.</span>'}</div>
      <div class="footer"><span>Modeller bir kez indirilir; sonra seslendirme internetsiz çalışır. Yarım kalan indirmede tamamlanan dosyalar korunur.</span></div>`
  } else {
    const u = S.update
    const state = { idle: 'Henüz denetlenmedi', checking: 'Denetleniyor…', current: 'Missing Sound güncel', available: `Yeni sürüm hazır: ${u.version}`,
                    downloading: `İndiriliyor · %${Math.floor(u.percent || 0)}${u.speed ? ` · ${Fmt.speed(u.speed)}` : ''}`, installing: 'Kuruluyor, uygulama yeniden açılacak…', error: u.error }[u.state] || ''
    const busy = ['checking', 'downloading', 'installing'].includes(u.state)
    box.innerHTML = `<div class="panel">
        ${row('Kurulu sürüm', `<span class="value">${esc(S.info.version || '—')}</span>`)}
        ${row('Durum', `<span class="note" style="white-space:normal;text-align:right;${u.state === 'error' ? 'color:#ff8078' : ''}">${esc(state)}</span>`)}
        ${u.state === 'available' && u.notes ? `<div class="notes">${esc(u.notes)}</div>` : ''}
        <div class="footer"><span>Güncellemeler GitHub'daki yayınlardan gelir; her açılışta ve altı saatte bir denetlenir.</span><span class="spacer"></span>
          ${u.state === 'available' ? '<button class="btn brand" data-act="update-install">Güncelle</button>' : `<button class="btn" data-act="update-check" ${busy ? 'disabled' : ''}>Şimdi denetle</button>`}</div>
      </div>`
  }
}

function renderOverlay() {
  const box = $('#overlay'), d = S.download, f = S.voiceForm, u = S.update
  let html = ''
  if (S.alert) {
    html = `<div class="card"><h3>${esc(S.alert.title)}</h3><p style="user-select:text">${esc(S.alert.text)}</p>
      <div class="actions"><button class="btn brand" data-act="alert-ok" id="alert-ok">Tamam</button></div></div>`
  } else if (f) {
    const r = f.rec
    const source = f.source === 'file'
      ? `<div class="field"><span class="label">Kayıt dosyası</span><div class="filebox ${f.path ? 'has' : ''}">${icon(f.path ? 'check' : 'wave', 15)}
          <span>${esc(f.path ? f.path.split(/[\\/]/).pop() : 'wav, mp3 ya da flac seç veya buraya sürükle')}</span><button class="btn small" data-act="vf-choose">Dosya seç…</button></div></div>`
      : `<div class="field"><span class="label">Mikrofon kaydı</span><div class="filebox ${f.path ? 'has' : ''}" style="border-style:solid">
          <button class="recbtn" data-act="vf-record" title="${r.state === 'recording' ? 'Kaydı bitir' : 'Kayda başla'}">${icon(r.state === 'recording' ? 'stop' : 'mic', 18)}</button>
          <div style="flex:1;min-width:0;display:flex;flex-direction:column;gap:6px"><span id="rec-status">${esc(recStatus(r))}</span><div class="meter"><i id="rec-meter"></i></div></div></div>
          ${r.state === 'denied' ? '<p>Mikrofon izni yok. Windows Ayarlar > Gizlilik ve güvenlik > Mikrofon bölümünden masaüstü uygulamalarına izin ver.</p>' : ''}</div>`
    const so = f.styleOf
    html = `<div class="card" id="voice-card" style="width:480px"><h3>${so ? `Duygu ekle · ${esc(so.name)}` : 'Ses klonla'}</h3>
      <label class="field"><span class="label">${so ? 'Duygu' : 'Ad'}</span><input class="input" id="vf-name" placeholder="${so ? 'Örneğin: Mutlu' : 'Örneğin: Benim sesim'}" value="${esc(f.name)}" spellcheck="false"></label>
      ${so ? `<div class="suggest">${S.styleSuggestions.map(n => `<button class="btn small" data-act="vf-suggest" data-name="${esc(n)}">${esc(n)}</button>`).join('')}</div>` : ''}
      <div class="seg"><button class="${f.source === 'file' ? 'on' : ''}" data-act="vf-source" data-source="file">${icon('doc', 12)}Dosyadan</button>
        <button class="${f.source === 'mic' ? 'on' : ''}" data-act="vf-source" data-source="mic">${icon('mic', 12)}Mikrofonla</button></div>
      ${source}
      ${so ? '' : `<div class="grid2"><label class="field"><span class="label">Dil</span><select class="input" id="vf-lang">${S.languages.map(l =>
          `<option value="${esc(l.code)}" ${l.code === f.lang ? 'selected' : ''}>${esc(l.name)}</option>`).join('')}</select></label>
        <label class="field"><span class="label">Not</span><input class="input" id="vf-note" placeholder="İsteğe bağlı" value="${esc(f.note)}"></label></div>`}
      <div class="hint">${icon('bulb')}<span>${so
        ? "İpucu: aynı kişi bu duyguyla 15–20 saniye okusun. Parçalar'da bir parçaya bu duyguyu seçince o parça bu kayıttan klonlanır; seçmediklerin ana kayıtla okunur."
        : 'İpucu: 15–20 saniye, sessiz bir odada, tek kişi konuşsun; müzik ve yankı olmasın. 6 saniyeden kısa kayıt kabul edilmez, 40 saniyeden uzunu kesilir.'}</span></div>
      ${f.error ? `<div class="error">${icon('alert')}<span>${esc(f.error)}</span></div>` : ''}
      <div class="actions">${f.saving ? '<i class="spin"></i><span class="note">Kayıt işleniyor…</span><span class="spacer"></span>' : ''}
        <button class="btn" data-act="vf-cancel">Vazgeç</button><button class="btn brand" data-act="vf-save" ${f.saving ? 'disabled' : ''}>Kaydet</button></div></div>`
  } else if (d && !d.started) {
    html = `<div class="card"><div class="headrow"><span class="avatar on">${icon('download', 18)}</span><div><h3>Model indirilsin mi?</h3>
        <p>${esc(d.name)} · yaklaşık ${Fmt.size(d.total)}</p></div></div>
      <p>Bu model bilgisayarında yok. Bir kez indirilir; sonra üretim internetsiz çalışır.${d.downloaded > 0 ? ` Daha önce ${Fmt.size(d.downloaded)} inmiş; kaldığı yerden sürer.` : ''}</p>
      ${d.thenGenerate || d.thenJob ? '<p>İndirme bitince seslendirme kendiliğinden başlar.</p>' : ''}
      <div class="actions"><button class="btn" data-act="download-close">Vazgeç</button>
        <button class="btn brand" data-act="download-start">${d.downloaded > 0 ? 'Sürdür' : 'İndir'}</button></div></div>`
  } else if (S.updatePopup && u.state === 'available') {
    html = `<div class="card"><div class="headrow"><span class="avatar on">${icon('refresh', 18)}</span><div><h3>Yeni sürüm: ${esc(u.version)}</h3>
        <p>Kurulu sürüm ${esc(S.info.version)}</p></div></div>
      ${u.notes ? `<div class="notes">${esc(u.notes)}</div>` : ''}
      <p>${isBusy() ? 'Süren iş bitince güncelle; kurulum uygulamayı yeniden açar.' : 'İndirilir, kurulur ve uygulama kendiliğinden yeniden açılır.'}</p>
      <div class="actions"><button class="btn" data-act="update-later">Sonra</button><button class="btn brand" data-act="update-install" ${isBusy() ? 'disabled' : ''}>Güncelle</button></div></div>`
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
    ? `<div class="title">Kayıtlı metinler</div>${S.texts.map(n => `<div class="item" data-act="load-text" data-name="${esc(n)}"><span>${esc(n)}</span>
        <button class="iconbtn" data-act="remove-text" data-name="${esc(n)}" title="Sil">${icon('trash', 12)}</button></div>`).join('')}`
    : '<div class="title">Kayıtlı metin yok</div>'
  m.innerHTML = `${list}<hr><div class="item" data-act="open-text-file"><span>Dosyadan Aç…</span></div>`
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
  $('#text').addEventListener('input', e => { S.text = e.target.value; S.textStats = ''; renderTextNote(); statsSoon()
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
    $('.cap', row).textContent = edited ? 'Metin değişti. Yeniden üretince bu metinle okunur.' : p.status === 'hata' ? (p.error || '') : p.status === 'bekliyor' ? 'Sesi yok, üretilmeyi bekliyor.' : ''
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

  // Files dropped on the window: a text on Seslendir, a recording on Seslerim or the voice form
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
    phase: 'ready', statusLine: 'Hazır · NVIDIA GeForce RTX 4070', page: 'generate', tab: 'general', generation: null, download: null, voiceForm: null,
    alert: null, lastNote: '', drafts: {}, selectedEntry: null, updatePopup: false, update: { ...S.update, state: 'current' }, setup: newSetup(),
  }, sampleState())
  const running = () => ({ line: '[4/6] üretiliyor · It was too small for the open sea…', done: 3, total: 6, remaining: 40, stopping: false, work: 'w1', parts: [3, 5], finished: new Set() })
  const scenes = {
    'generate-idle': () => {},
    'generate-running': () => { S.generation = running() },
    voices: () => { S.page = 'voices' },
    'voices-empty': () => { S.page = 'voices'; S.voices = []; S.voiceSlug = '' },
    'voice-form': () => { S.page = 'voices'; S.voiceForm = { name: 'Benim sesim', lang: 'tr', note: '', source: 'mic', path: '', error: null, saving: false, rec: { state: 'recording', seconds: 8 } } },
    'parts-list': () => { S.page = 'parts'; S.drafts = { 1: 'Every morning he climbed the iron stairs and wrote a single line in the logbook.' }; S.lastNote = "1 parça üretilemedi. Parçalar'da kırmızı olanları yeniden üret." },
    'parts-running': () => { S.page = 'parts'; S.generation = running() },
    'parts-split': () => { S.page = 'parts'; S.parts = S.parts.map(p => ({ ...p, status: 'bekliyor', seconds: 0, path: '', error: '' })); Object.assign(S.works[0], { ready: 0, failed: 0, seconds: 0 })
      S.lastNote = "Parçalara bölündü, henüz üretilmedi. Her parçanın duygusunu seç, sonra Üret'e bas." },
    'voice-style-form': () => { S.page = 'voices'; S.voiceForm = { name: 'Mutlu', lang: 'en', note: '', source: 'file', path: 'C:\\ornek\\mutlu_okuma.wav', error: null, saving: false, rec: { state: 'idle', seconds: 0 }, styleOf: { slug: 'anlatici', name: 'Anlatıcı' } } },
    'parts-empty': () => { S.page = 'parts'; S.works = []; S.parts = []; S.workID = null },
    history: () => { S.page = 'history'; S.selectedEntry = 'a.wav'; S.player = { file: 'a.wav', title: 'The lighthouse keeper', path: 'C:\\ornek\\a.wav' } },
    'history-empty': () => { S.page = 'history'; S.history = []; S.player = null },
    'settings-general': () => { S.page = 'settings'; S.player = null },
    'settings-generation': () => { S.page = 'settings'; S.tab = 'generation' },
    'settings-models': () => { S.page = 'settings'; S.tab = 'models'; S.download = { kind: 'turbo', name: 'Turbo (İngilizce, hızlı)', downloaded: 1.800e9, total: 4.000e9, running: true, started: true, stopped: false, error: null, thenGenerate: false, speed: 11.400e6, remaining: 193 } },
    'settings-update': () => { S.page = 'settings'; S.tab = 'update'; S.update = { state: 'available', version: '0.3.0', notes: 'Parçalar sayfası: hatalı parçayı düzeltip yeniden üret.\nGeçmiş günlere göre katlanır.', percent: 0, speed: 0, error: '' } },
    'download-confirm': () => { S.download = { kind: 'cokdilli', name: 'Çok dilli (23 dil)', downloaded: 0, total: 3.200e9, running: false, started: false, stopped: false, error: null, thenGenerate: true, speed: null, remaining: null } },
    'update-available': () => { S.update = { state: 'available', version: '0.3.0', notes: 'Parçalar sayfası: hatalı parçayı düzeltip yeniden üret.', percent: 0, speed: 0, error: '' }; S.updatePopup = true },
    setup: () => { S.phase = 'setup'; for (const m of [['uv', 'done', 'uv 0.9'], ['python', 'done', 'Python 3.11'], ['venv', 'done', ''], ['deps', 'start', '']]) applySetup(S.setup, { step: m[0], status: m[1], message: m[2] })
      applySetup(S.setup, { step: 'deps', status: 'log', message: 'İniyor: torch (2,4 GB)' }) },
    failed: () => { S.phase = 'failed'; S.failure = 'Ses motoru iki kez kapandı (çıkış kodu 1). Ayrıntılar: C:\\Users\\sen\\AppData\\Roaming\\SesStudyosu\\logs\\engine.log' },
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
