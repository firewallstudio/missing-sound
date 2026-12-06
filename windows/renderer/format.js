// Formatting, the two languages and small state helpers, no DOM. The same rules as the Mac app's
// SesStudyosuKit, so both apps show the same words. Loaded by the page, by the main process
// (require) and by the tests (`npm test`).

/// The app's two languages. English is the default; Turkish is chosen in Settings > General.
/// The main process owns and stores the choice; the page asks for it at start.
const Lang = {
  current: 'en',
  all: ['en', 'tr'],
  /// Each language's own name, the same in both languages.
  names: { en: 'English', tr: 'Türkçe' },
  /// "tr", "TR", "tr_TR" -> "tr"; anything that is not a language -> null.
  parse(value) {
    const code = String(value ?? '').trim().toLowerCase().slice(0, 2)
    return Lang.all.includes(code) ? code : null
  },
  /// APP_LANG wins (tests, screenshots), then the stored choice, then English.
  resolve(env, stored) { return Lang.parse(env) || Lang.parse(stored) || 'en' },
  set(value) { Lang.current = Lang.parse(value) || 'en'; return Lang.current },
}

/// The text in the current language. Both texts stand at the call site: L('Save', 'Kaydet').
function L(en, tr) { return Lang.current === 'tr' ? tr : en }
/// The same for a given language; left out, it is the current one.
function pick(lang, en, tr) { return (lang || Lang.current) === 'tr' ? tr : en }

/// The project name a new text starts with. It means "no name": the engine then titles the
/// work with the text's first words. Both languages' names count, in either language.
const ProjectName = {
  standard(lang) { return pick(lang, 'Voiceover', 'Seslendirme') },
  isStandard(name) {
    const n = String(name ?? '').trim().toLowerCase()
    return !n || Lang.all.some(l => ProjectName.standard(l).toLowerCase() === n)
  },
  /// What `generate.start` and `works.create` get: empty for "no name".
  forEngine(name) { return ProjectName.isStandard(name) ? '' : String(name).trim() },
}

/// Every function takes the language last; left out, it is the current one.
const Fmt = {
  /// "0.65", Turkish "0,65": a decimal point in English, a comma in Turkish, no grouping.
  decimal(value, digits = 1, lang) {
    const s = value.toFixed(digits)
    return pick(lang, s, s.replace('.', ','))
  },

  /// "1,100", Turkish "1.100": a whole number with the language's grouping.
  integer(n, lang) { return String(Math.round(n)).replace(/\B(?=(\d{3})+(?!\d))/g, pick(lang, ',', '.')) },

  /// English plural: "1 part", "2 parts".
  count(n, one, many) { return `${n} ${n === 1 ? one : many}` },

  /// "37%", Turkish "%37" (rounded down).
  percent(fraction, lang) {
    const n = Math.floor(Math.max(0, Number.isFinite(fraction) ? fraction : 0) * 100 + 1e-9)   // 0.57 * 100 is 56.99…
    return pick(lang, `${n}%`, `%${n}`)
  },

  /// "1:23", "24:05", "1:02:03"
  clock(seconds) {
    const s = Math.max(0, Number.isFinite(seconds) ? Math.floor(seconds) : 0)
    const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), sec = s % 60
    const two = n => String(n).padStart(2, '0')
    return h > 0 ? `${h}:${two(m)}:${two(sec)}` : `${m}:${two(sec)}`
  },

  /// "12 / 144 parts", "12 / 144 parça"
  parts(done, total, lang) { return `${done} / ${pick(lang, Fmt.count(total, 'part', 'parts'), `${total} parça`)}` },

  /// "24 s", Turkish "24 sn"
  seconds(n, lang) { return pick(lang, `${n} s`, `${n} sn`) },

  /// "3.2 GB", "640 MB"; Turkish "3,2 GB"
  size(bytes, lang) {
    const gb = bytes / 1e9
    return gb >= 1 ? `${Fmt.decimal(gb, 1, lang)} GB` : `${Math.round(bytes / 1e6)} MB`
  },

  /// "2.4 MB/s", "640 KB/s"; Turkish "2,4 MB/sn", "640 KB/sn"
  speed(bytesPerSecond, lang) {
    const unit = pick(lang, 's', 'sn')
    const mb = bytesPerSecond / 1e6
    return mb >= 1 ? `${Fmt.decimal(mb, 1, lang)} MB/${unit}` : `${Math.round(bytesPerSecond / 1e3)} KB/${unit}`
  },

  /// "About 3 min left", "40 s left" (Turkish "Kalan yaklaşık 3 dk", "Kalan 40 sn"),
  /// null while there is nothing to estimate yet.
  remaining(seconds, lang) {
    if (seconds == null || !Number.isFinite(seconds) || seconds < 0) return null
    if (seconds < 60) {
      const s = Math.max(1, Math.round(seconds))
      return pick(lang, `${s} s left`, `Kalan ${s} sn`)
    }
    const minutes = Math.round(seconds / 60)
    if (minutes < 60) return pick(lang, `About ${minutes} min left`, `Kalan yaklaşık ${minutes} dk`)
    const h = Math.floor(minutes / 60), m = minutes % 60
    return pick(lang, `About ${h} h ${m} min left`, `Kalan yaklaşık ${h} sa ${m} dk`)
  },

  /// "1 word", "250 words", "250 kelime"
  words(n, lang) { return pick(lang, Fmt.count(n, 'word', 'words'), `${n} kelime`) },

  /// "3 generations", "3 üretim": finished outputs on the History page.
  generations(n, lang) { return pick(lang, Fmt.count(n, 'generation', 'generations'), `${n} üretim`) },

  /// "3615 words · 144 parts · about 24.1 min", "3615 kelime · 144 parça · yaklaşık 24,1 dk"
  stats(words, chunks, minutes, lang) {
    const m = Fmt.decimal(minutes, 1, lang)
    const time = minutes < 1 ? pick(lang, 'less than 1 minute', '1 dakikadan kısa') : pick(lang, `about ${m} min`, `yaklaşık ${m} dk`)
    return `${Fmt.words(words, lang)} · ${pick(lang, Fmt.count(chunks, 'part', 'parts'), `${chunks} parça`)} · ${time}`
  },

  /// "2 voices, 1 text, 5 generations imported", "2 ses, 1 metin, 5 üretim aktarıldı"
  imported(voices, texts, outputs, lang) {
    if (voices + texts + outputs === 0) return pick(lang, 'Found nothing new to import.', 'Aktarılacak yeni bir şey bulunamadı.')
    return pick(lang,
      `${Fmt.count(voices, 'voice', 'voices')}, ${Fmt.count(texts, 'text', 'texts')}, ${Fmt.count(outputs, 'generation', 'generations')} imported`,
      `${voices} ses, ${texts} metin, ${outputs} üretim aktarıldı`)
  },

  /// Groups items by the day part of their "yyyy-MM-dd HH:mm" stamp, keeping the given order.
  dayGroups(items, created = x => x.created) {
    const groups = []
    const byKey = new Map()
    for (const item of items) {
      const key = String(created(item) || '').slice(0, 10)
      if (!byKey.has(key)) { byKey.set(key, { key, items: [] }); groups.push(byKey.get(key)) }
      byKey.get(key).items.push(item)
    }
    return groups
  },

  /// "Today", "Yesterday", "December 3" (this year) or "December 3, 2025";
  /// Turkish "Bugün", "Dün", "3 Aralık", "3 Aralık 2025".
  dayTitle(key, today = new Date(), lang) {
    const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(key)
    if (!m) return key || pick(lang, 'Unknown date', 'Tarihi bilinmeyen')
    const [y, mo, d] = [Number(m[1]), Number(m[2]), Number(m[3])]
    const start = new Date(today.getFullYear(), today.getMonth(), today.getDate())
    const days = Math.round((start - new Date(y, mo - 1, d)) / 86400000)
    if (days === 0) return pick(lang, 'Today', 'Bugün')
    if (days === 1) return pick(lang, 'Yesterday', 'Dün')
    const months = pick(lang,
      ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'],
      ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'])
    const name = months[Math.max(0, Math.min(11, mo - 1))]
    const thisYear = y === today.getFullYear()
    return pick(lang, thisYear ? `${name} ${d}` : `${name} ${d}, ${y}`, thisYear ? `${d} ${name}` : `${d} ${name} ${y}`)
  },

  /// Mirrors core.resolve_model: any language but English uses the multilingual model.
  resolveModel(choice, lang) {
    if (lang !== 'en') return 'cokdilli'
    return choice === 'otomatik' ? 'standart' : choice
  },

  suggestedVoiceName(file, lang) {
    const base = String(file).split(/[\\/]/).pop().replace(/\.[^.]+$/, '')
    const name = base.replace(/[_-]+/g, ' ').trim()
    return name ? name[0].toLocaleUpperCase(pick(lang, 'en', 'tr')) + name.slice(1) : pick(lang, 'New voice', 'Yeni ses')
  },

  escape(s) {
    return String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]))
  },
}

/// Estimates time left from chunk progress; nil until two progress points exist.
class ETA {
  reset() { this.start = null; this.startDone = 0 }
  update(done, total, now = Date.now()) {
    if (this.start == null) { this.start = now; this.startDone = done; return null }
    const made = done - this.startDone, elapsed = (now - this.start) / 1000
    if (made <= 0 || elapsed <= 0) return null
    return elapsed / made * Math.max(0, total - done)
  }
}

/// Download speed over the last seconds. A jump back in bytes (a restart) starts over.
class TransferRate {
  constructor(windowSeconds = 8) { this.window = windowSeconds; this.samples = [] }
  reset() { this.samples = [] }
  update(bytes, now = Date.now() / 1000) {
    const last = this.samples[this.samples.length - 1]
    if (last && bytes < last.bytes) this.samples = []
    this.samples.push({ bytes, t: now })
    while (this.samples.length > 2 && now - this.samples[0].t > this.window) this.samples.shift()
    return this.rate
  }
  get rate() {
    if (this.samples.length < 2) return null
    const a = this.samples[0], b = this.samples[this.samples.length - 1]
    return b.t > a.t ? (b.bytes - a.bytes) / (b.t - a.t) : null
  }
  remaining(total) {
    const r = this.rate, last = this.samples[this.samples.length - 1]
    return r && r > 0 && last ? Math.max(0, total - last.bytes) / r : null
  }
}

/// Progress of the setup script, built from its JSON lines (bootstrap.ps1 / bootstrap.sh).
const SETUP_STEPS = ['uv', 'python', 'venv', 'deps', 'verify']
function setupTitle(step, lang) {
  return { uv: pick(lang, 'Installer', 'Kurulum aracı'), python: 'Python', venv: pick(lang, 'Environment', 'Çalışma ortamı'),
           deps: pick(lang, 'Packages', 'Paketler'), verify: pick(lang, 'Check', 'Doğrulama') }[step] || step
}
function newSetup() { return { states: {}, messages: {}, lastLog: '', skipped: false, error: null } }
function applySetup(setup, msg) {
  const { step, status, message = '' } = msg
  if (step === 'all') {
    if (status === 'skip') { setup.skipped = true; for (const id of SETUP_STEPS) setup.states[id] = 'done' }
    return setup
  }
  if (!SETUP_STEPS.includes(step)) return setup
  if (status === 'log') { setup.lastLog = message; return setup }
  setup.states[step] = { start: 'running', done: 'done', skip: 'done', error: 'failed' }[status] || setup.states[step]
  setup.messages[step] = message
  if (status === 'error') setup.error = { step, message }
  return setup
}

/// 16-bit mono WAV from Float32 samples (the microphone recording for "Clone a voice").
function encodeWav(chunks, sampleRate) {
  const length = chunks.reduce((n, c) => n + c.length, 0)
  const buffer = new ArrayBuffer(44 + length * 2)
  const view = new DataView(buffer)
  const text = (offset, s) => { for (let i = 0; i < s.length; i++) view.setUint8(offset + i, s.charCodeAt(i)) }
  text(0, 'RIFF'); view.setUint32(4, 36 + length * 2, true); text(8, 'WAVE'); text(12, 'fmt ')
  view.setUint32(16, 16, true); view.setUint16(20, 1, true); view.setUint16(22, 1, true)
  view.setUint32(24, sampleRate, true); view.setUint32(28, sampleRate * 2, true)
  view.setUint16(32, 2, true); view.setUint16(34, 16, true); text(36, 'data'); view.setUint32(40, length * 2, true)
  let offset = 44
  for (const chunk of chunks) {
    for (let i = 0; i < chunk.length; i++, offset += 2) {
      const s = Math.max(-1, Math.min(1, chunk[i]))
      view.setInt16(offset, s < 0 ? s * 0x8000 : s * 0x7fff, true)
    }
  }
  return buffer
}

/// Release notes on GitHub are English first, then the same list in Turkish under "## Türkçe"
/// (release.sh writes both). The app shows the part in its language: above the heading in
/// English, below it in Turkish; notes without the heading are shown whole.
/// The updater hands the notes over with the tags stripped, so the heading may be a bare line.
function releaseNotes(text, lang) {
  const lines = String(text || '').replace(/\r\n/g, '\n').split('\n')
  const i = lines.findIndex(l => /^(##\s*)?Türkçe$/.test(l.trim()))
  if (i < 0) return lines.join('\n').trim()
  return pick(lang, lines.slice(0, i), lines.slice(i + 1)).join('\n').trim()
}

if (typeof module !== 'undefined') module.exports = { Lang, L, pick, ProjectName, Fmt, ETA, TransferRate, SETUP_STEPS, setupTitle, newSetup, applySetup, encodeWav, releaseNotes }
