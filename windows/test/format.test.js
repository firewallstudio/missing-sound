const test = require('node:test')
const assert = require('node:assert/strict')
const { Lang, L, ProjectName, Fmt, ETA, TransferRate, SETUP_STEPS, setupTitle, newSetup, applySetup, encodeWav, releaseNotes } = require('../renderer/format.js')
const { LineBuffer } = require('../lib/engine.js')
const { sampleState, sampleNotes } = require('../renderer/sample.js')

/// Runs `body` with `lang` as the current language, then puts English back.
function inLanguage(lang, body) {
  Lang.set(lang)
  try { return body() } finally { Lang.set('en') }
}

test('the language: English by default, APP_LANG first, then the stored choice', () => {
  assert.equal(Lang.current, 'en')
  assert.equal(Lang.parse('tr'), 'tr')
  assert.equal(Lang.parse(' TR_tr '), 'tr')
  assert.equal(Lang.parse('de'), null)
  assert.equal(Lang.parse(undefined), null)
  assert.equal(Lang.resolve(undefined, undefined), 'en')
  assert.equal(Lang.resolve(undefined, 'tr'), 'tr')
  assert.equal(Lang.resolve('en', 'tr'), 'en')
  assert.equal(Lang.resolve('xx', 'tr'), 'tr')
  assert.deepEqual(Lang.all.map(l => Lang.names[l]), ['English', 'Türkçe'])
})

test('L picks the text of the current language', () => {
  assert.equal(L('Generate', 'Seslendir'), 'Generate')
  assert.equal(inLanguage('tr', () => L('Generate', 'Seslendir')), 'Seslendir')
  assert.equal(L('Generate', 'Seslendir'), 'Generate')
  assert.equal(Lang.set('nonsense'), 'en')
})

test('a project with no name is sent empty, in either language', () => {
  assert.equal(ProjectName.standard(), 'Voiceover')
  assert.equal(ProjectName.standard('tr'), 'Seslendirme')
  assert.equal(inLanguage('tr', () => ProjectName.standard()), 'Seslendirme')
  for (const name of ['', '  ', 'Voiceover', 'seslendirme', ' VOICEOVER ']) assert.equal(ProjectName.forEngine(name), '', name)
  assert.equal(ProjectName.forEngine(' Chapter 3 '), 'Chapter 3')
  assert.ok(!ProjectName.isStandard('Voiceover 2'))
})

test('clock, size, speed and remaining read like the Mac app (Turkish)', () => {
  assert.equal(Fmt.clock(83), '1:23')
  assert.equal(Fmt.clock(3723), '1:02:03')
  assert.equal(Fmt.size(3.2e9, 'tr'), '3,2 GB')
  assert.equal(Fmt.size(640e6, 'tr'), '640 MB')
  assert.equal(Fmt.speed(2.4e6, 'tr'), '2,4 MB/sn')
  assert.equal(Fmt.speed(640e3, 'tr'), '640 KB/sn')
  assert.equal(Fmt.remaining(40, 'tr'), 'Kalan 40 sn')
  assert.equal(Fmt.remaining(193, 'tr'), 'Kalan yaklaşık 3 dk')
  assert.equal(Fmt.remaining(4000, 'tr'), 'Kalan yaklaşık 1 sa 7 dk')
  assert.equal(Fmt.remaining(null, 'tr'), null)
  assert.equal(Fmt.stats(3615, 144, 24.1, 'tr'), '3615 kelime · 144 parça · yaklaşık 24,1 dk')
  assert.equal(Fmt.stats(46, 3, 0.3, 'tr'), '46 kelime · 3 parça · 1 dakikadan kısa')
  assert.equal(Fmt.parts(12, 144, 'tr'), '12 / 144 parça')
  assert.equal(Fmt.percent(0.379, 'tr'), '%37')
  assert.equal(Fmt.decimal(0.65, 2, 'tr'), '0,65')
  assert.equal(Fmt.integer(1100, 'tr'), '1.100')
  assert.equal(Fmt.seconds(24, 'tr'), '24 sn')
  assert.equal(Fmt.words(1, 'tr'), '1 kelime')
  assert.equal(Fmt.generations(3, 'tr'), '3 üretim')
  assert.equal(Fmt.imported(2, 1, 5, 'tr'), '2 ses, 1 metin, 5 üretim aktarıldı')
  assert.equal(Fmt.imported(0, 0, 0, 'tr'), 'Aktarılacak yeni bir şey bulunamadı.')
})

test('the same numbers in English: a decimal point, plurals, the percent sign after', () => {
  assert.equal(Fmt.size(3.2e9), '3.2 GB')
  assert.equal(Fmt.size(640e6), '640 MB')
  assert.equal(Fmt.speed(2.4e6), '2.4 MB/s')
  assert.equal(Fmt.speed(640e3), '640 KB/s')
  assert.equal(Fmt.remaining(40), '40 s left')
  assert.equal(Fmt.remaining(193), 'About 3 min left')
  assert.equal(Fmt.remaining(4000), 'About 1 h 7 min left')
  assert.equal(Fmt.remaining(-1), null)
  assert.equal(Fmt.stats(3615, 144, 24.1), '3615 words · 144 parts · about 24.1 min')
  assert.equal(Fmt.stats(1, 1, 0.3), '1 word · 1 part · less than 1 minute')
  assert.equal(Fmt.parts(12, 144), '12 / 144 parts')
  assert.equal(Fmt.parts(1, 1), '1 / 1 part')
  assert.equal(Fmt.percent(0.379), '37%')
  assert.equal(Fmt.percent(0.57), '57%')
  assert.equal(Fmt.percent(1), '100%')
  assert.equal(Fmt.decimal(0.65, 2), '0.65')
  assert.equal(Fmt.integer(1100), '1,100')
  assert.equal(Fmt.integer(950), '950')
  assert.equal(Fmt.seconds(24), '24 s')
  assert.equal(Fmt.words(1), '1 word')
  assert.equal(Fmt.words(250), '250 words')
  assert.equal(Fmt.generations(1), '1 generation')
  assert.equal(Fmt.imported(2, 1, 5), '2 voices, 1 text, 5 generations imported')
  assert.equal(Fmt.imported(0, 0, 0), 'Found nothing new to import.')
})

test('formatters follow the current language when none is given', () => {
  assert.equal(inLanguage('tr', () => Fmt.size(3.2e9)), '3,2 GB')
  assert.equal(inLanguage('tr', () => Fmt.percent(0.5)), '%50')
  assert.equal(inLanguage('tr', () => Fmt.size(3.2e9, 'en')), '3.2 GB')
  assert.equal(Fmt.size(3.2e9), '3.2 GB')
})

test('history groups by day and names today and yesterday', () => {
  const today = new Date(2026, 11, 6)
  const groups = Fmt.dayGroups([{ created: '2026-12-06 17:42' }, { created: '2026-12-06 09:00' }, { created: '2026-12-05 22:18' }, { created: '2025-11-30 10:00' }])
  assert.deepEqual(groups.map(g => [g.key, g.items.length]), [['2026-12-06', 2], ['2026-12-05', 1], ['2025-11-30', 1]])
  assert.equal(Fmt.dayTitle('2026-12-06', today, 'tr'), 'Bugün')
  assert.equal(Fmt.dayTitle('2026-12-05', today, 'tr'), 'Dün')
  assert.equal(Fmt.dayTitle('2026-12-01', today, 'tr'), '1 Aralık')
  assert.equal(Fmt.dayTitle('2025-11-30', today, 'tr'), '30 Kasım 2025')
  assert.equal(Fmt.dayTitle('', today, 'tr'), 'Tarihi bilinmeyen')
  assert.equal(Fmt.dayTitle('2026-12-06', today), 'Today')
  assert.equal(Fmt.dayTitle('2026-12-05', today), 'Yesterday')
  assert.equal(Fmt.dayTitle('2026-12-01', today), 'December 1')
  assert.equal(Fmt.dayTitle('2025-11-30', today), 'November 30, 2025')
  assert.equal(Fmt.dayTitle('', today), 'Unknown date')
  assert.equal(Fmt.dayTitle('someday', today), 'someday')
  assert.equal(inLanguage('tr', () => Fmt.dayTitle('2026-12-06', today)), 'Bugün')
})

test('the model follows the language', () => {
  assert.equal(Fmt.resolveModel('otomatik', 'en'), 'standart')
  assert.equal(Fmt.resolveModel('turbo', 'en'), 'turbo')
  assert.equal(Fmt.resolveModel('turbo', 'tr'), 'cokdilli')
})

test('voice name comes from the file name, on both path styles', () => {
  assert.equal(Fmt.suggestedVoiceName('C:\\Users\\a\\benim_sesim-2.wav'), 'Benim sesim 2')
  assert.equal(Fmt.suggestedVoiceName('/tmp/ışık.mp3', 'tr'), 'Işık')
  assert.equal(Fmt.suggestedVoiceName('/tmp/interview.mp3'), 'Interview')
  assert.equal(Fmt.suggestedVoiceName('/tmp/istanbul.mp3', 'tr'), 'İstanbul')
  assert.equal(Fmt.suggestedVoiceName('/tmp/_.wav'), 'New voice')
  assert.equal(Fmt.suggestedVoiceName('/tmp/_.wav', 'tr'), 'Yeni ses')
  assert.equal(Fmt.escape('<a href="x">&</a>'), '&lt;a href=&quot;x&quot;&gt;&amp;&lt;/a&gt;')
})

test('time left needs two progress points', () => {
  const eta = new ETA(); eta.reset()
  assert.equal(eta.update(1, 10, 0), null)
  assert.equal(eta.update(3, 10, 20000), 70)
})

test('download speed restarts when the byte count jumps back', () => {
  const r = new TransferRate()
  r.update(0, 0); assert.equal(r.update(10e6, 2), 5e6)
  assert.equal(r.remaining(30e6), 4)
  assert.equal(r.update(1e6, 3), null)
})

test('setup lines become step states', () => {
  const s = newSetup()
  applySetup(s, { step: 'uv', status: 'start' }); assert.equal(s.states.uv, 'running')
  applySetup(s, { step: 'uv', status: 'done', message: 'uv 0.9' }); assert.equal(s.states.uv, 'done')
  applySetup(s, { step: 'deps', status: 'log', message: 'torch' }); assert.equal(s.lastLog, 'torch')
  applySetup(s, { step: 'deps', status: 'error', message: 'No network' }); assert.deepEqual(s.error, { step: 'deps', message: 'No network' })
  const skipped = applySetup(newSetup(), { step: 'all', status: 'skip' })
  assert.ok(skipped.skipped && skipped.states.verify === 'done')
})

test('setup steps are named in both languages', () => {
  assert.deepEqual(SETUP_STEPS.map(s => setupTitle(s)), ['Installer', 'Python', 'Environment', 'Packages', 'Check'])
  assert.deepEqual(SETUP_STEPS.map(s => setupTitle(s, 'tr')), ['Kurulum aracı', 'Python', 'Çalışma ortamı', 'Paketler', 'Doğrulama'])
})

test('a recording becomes a 16-bit mono WAV', () => {
  const wav = new DataView(encodeWav([new Float32Array([0, 1, -1]), new Float32Array([0.5])], 48000))
  assert.equal(wav.byteLength, 44 + 8)
  assert.equal(String.fromCharCode(wav.getUint8(0), wav.getUint8(1), wav.getUint8(2), wav.getUint8(3)), 'RIFF')
  assert.equal(wav.getUint32(24, true), 48000)
  assert.equal(wav.getInt16(46, true), 32767)
  assert.equal(wav.getInt16(48, true), -32768)
})

test('engine output splits into whole lines, CRLF included', () => {
  const b = new LineBuffer()
  assert.deepEqual(b.push('{"a":1}\r\n{"b"'), ['{"a":1}'])
  assert.deepEqual(b.push(':2}\n\n'), ['{"b":2}'])
})

test('sample state for screenshots is complete and follows the language', () => {
  const s = sampleState(new Date(2026, 11, 6))
  assert.equal(s.history[0].created, '2026-12-06 17:42')
  assert.equal(s.parts.filter(p => p.status === 'hazir').length, s.works[0].ready)
  assert.deepEqual(s.languages.map(l => l.name), ['English', 'Turkish', 'German'])
  assert.equal(s.voices[0].styles[0].name, 'Happy')
  const tr = inLanguage('tr', () => sampleState(new Date(2026, 11, 6)))
  assert.deepEqual(tr.languages.map(l => l.name), ['İngilizce', 'Türkçe', 'Almanca'])
  assert.equal(tr.voices[0].styles[0].name, 'Mutlu')
  assert.equal(tr.voices[0].styles[0].key, s.voices[0].styles[0].key)
  assert.equal(tr.voices[0].name, s.voices[0].name)
})

test('release notes: English above the heading, Turkish below, notes without one whole', () => {
  const body = '- Emotions\n- Windows\n\n## Türkçe\n\n- Duygular\n- Windows\n'
  assert.equal(releaseNotes(body, 'en'), '- Emotions\n- Windows')
  assert.equal(releaseNotes(body, 'tr'), '- Duygular\n- Windows')
  assert.equal(releaseNotes(body), '- Emotions\n- Windows')
  assert.equal(inLanguage('tr', () => releaseNotes(body)), '- Duygular\n- Windows')
  // The updater strips tags: the heading arrives as a bare line
  assert.equal(releaseNotes('Emotions\r\nTürkçe\r\nDuygular', 'tr'), 'Duygular')
  assert.equal(releaseNotes('Emotions\r\nTürkçe\r\nDuygular', 'en'), 'Emotions')
  assert.equal(releaseNotes(' - Duygular\n', 'tr'), '- Duygular')
  assert.equal(releaseNotes(' - Only English\n', 'en'), '- Only English')
  assert.equal(releaseNotes('Türkçe sürüm notu', 'en'), 'Türkçe sürüm notu')
  assert.equal(releaseNotes(undefined, 'tr'), '')
  assert.equal(releaseNotes(sampleNotes(), 'en').split('\n').length, releaseNotes(sampleNotes(), 'tr').split('\n').length)
})
