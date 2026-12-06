// Formatting and small state helpers, no DOM. The same rules as the Mac app's SesStudyosuKit,
// so both apps show the same words. Tested with `npm test`.
const Fmt = {
  decimal(value, digits = 1) { return value.toFixed(digits).replace('.', ',') },

  /// "1:23", "24:05", "1:02:03"
  clock(seconds) {
    const s = Math.max(0, Number.isFinite(seconds) ? Math.floor(seconds) : 0)
    const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), sec = s % 60
    const two = n => String(n).padStart(2, '0')
    return h > 0 ? `${h}:${two(m)}:${two(sec)}` : `${m}:${two(sec)}`
  },

  parts(done, total) { return `${done} / ${total} parça` },

  /// "3,2 GB", "640 MB"
  size(bytes) {
    const gb = bytes / 1e9
    return gb >= 1 ? `${Fmt.decimal(gb)} GB` : `${Math.round(bytes / 1e6)} MB`
  },

  /// "2,4 MB/sn", "640 KB/sn"
  speed(bytesPerSecond) {
    const mb = bytesPerSecond / 1e6
    return mb >= 1 ? `${Fmt.decimal(mb)} MB/sn` : `${Math.round(bytesPerSecond / 1e3)} KB/sn`
  },

  remaining(seconds) {
    if (seconds == null || !Number.isFinite(seconds) || seconds < 0) return null
    if (seconds < 60) return `Kalan ${Math.max(1, Math.round(seconds))} sn`
    const minutes = Math.round(seconds / 60)
    return minutes < 60 ? `Kalan yaklaşık ${minutes} dk` : `Kalan yaklaşık ${Math.floor(minutes / 60)} sa ${minutes % 60} dk`
  },

  /// "3615 kelime · 144 parça · yaklaşık 24,1 dk"
  stats(words, chunks, minutes) {
    const time = minutes < 1 ? '1 dakikadan kısa' : `yaklaşık ${Fmt.decimal(minutes)} dk`
    return `${words} kelime · ${chunks} parça · ${time}`
  },

  imported(voices, texts, outputs) {
    if (voices + texts + outputs === 0) return 'Aktarılacak yeni bir şey bulunamadı.'
    return `${voices} ses, ${texts} metin, ${outputs} üretim aktarıldı`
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

  /// "Bugün", "Dün", "3 Aralık" (this year) or "3 Aralık 2025".
  dayTitle(key, today = new Date()) {
    const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(key)
    if (!m) return key || 'Tarihi bilinmeyen'
    const [y, mo, d] = [Number(m[1]), Number(m[2]), Number(m[3])]
    const start = new Date(today.getFullYear(), today.getMonth(), today.getDate())
    const days = Math.round((start - new Date(y, mo - 1, d)) / 86400000)
    if (days === 0) return 'Bugün'
    if (days === 1) return 'Dün'
    const months = ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık']
    const name = months[Math.max(0, Math.min(11, mo - 1))]
    return y === today.getFullYear() ? `${d} ${name}` : `${d} ${name} ${y}`
  },

  /// Mirrors core.resolve_model: any language but English uses the multilingual model.
  resolveModel(choice, lang) {
    if (lang !== 'en') return 'cokdilli'
    return choice === 'otomatik' ? 'standart' : choice
  },

  suggestedVoiceName(file) {
    const base = String(file).split(/[\\/]/).pop().replace(/\.[^.]+$/, '')
    const name = base.replace(/[_-]+/g, ' ').trim()
    return name ? name[0].toLocaleUpperCase('tr') + name.slice(1) : 'Yeni ses'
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
const SETUP_STEPS = [['uv', 'Kurulum aracı'], ['python', 'Python'], ['venv', 'Çalışma ortamı'], ['deps', 'Paketler'], ['verify', 'Doğrulama']]
function newSetup() { return { states: {}, messages: {}, lastLog: '', skipped: false, error: null } }
function applySetup(setup, msg) {
  const { step, status, message = '' } = msg
  if (step === 'all') {
    if (status === 'skip') { setup.skipped = true; for (const [id] of SETUP_STEPS) setup.states[id] = 'done' }
    return setup
  }
  if (!SETUP_STEPS.some(([id]) => id === step)) return setup
  if (status === 'log') { setup.lastLog = message; return setup }
  setup.states[step] = { start: 'running', done: 'done', skip: 'done', error: 'failed' }[status] || setup.states[step]
  setup.messages[step] = message
  if (status === 'error') setup.error = { step, message }
  return setup
}

/// 16-bit mono WAV from Float32 samples (the microphone recording for "Ses klonla").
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
/// (release.sh writes both). The app shows the Turkish part; notes without it are shown whole.
/// The updater hands the notes over with the tags stripped, so the heading may be a bare line.
function turkishNotes(text) {
  const lines = String(text || '').replace(/\r\n/g, '\n').split('\n')
  const i = lines.findIndex(l => /^(##\s*)?Türkçe$/.test(l.trim()))
  return (i < 0 ? lines : lines.slice(i + 1)).join('\n').trim()
}

if (typeof module !== 'undefined') module.exports = { Fmt, ETA, TransferRate, SETUP_STEPS, newSetup, applySetup, encodeWav, turkishNotes }
