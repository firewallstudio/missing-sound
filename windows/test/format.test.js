const test = require('node:test')
const assert = require('node:assert/strict')
const { Fmt, ETA, TransferRate, newSetup, applySetup, encodeWav, turkishNotes } = require('../renderer/format.js')
const { LineBuffer } = require('../lib/engine.js')
const { sampleState } = require('../renderer/sample.js')

test('clock, size, speed and remaining read like the Mac app', () => {
  assert.equal(Fmt.clock(83), '1:23')
  assert.equal(Fmt.clock(3723), '1:02:03')
  assert.equal(Fmt.size(3.2e9), '3,2 GB')
  assert.equal(Fmt.size(640e6), '640 MB')
  assert.equal(Fmt.speed(2.4e6), '2,4 MB/sn')
  assert.equal(Fmt.remaining(40), 'Kalan 40 sn')
  assert.equal(Fmt.remaining(193), 'Kalan yaklaşık 3 dk')
  assert.equal(Fmt.remaining(null), null)
  assert.equal(Fmt.stats(3615, 144, 24.1), '3615 kelime · 144 parça · yaklaşık 24,1 dk')
})

test('history groups by day and names today and yesterday', () => {
  const today = new Date(2026, 11, 6)
  const groups = Fmt.dayGroups([{ created: '2026-12-06 17:42' }, { created: '2026-12-06 09:00' }, { created: '2026-12-05 22:18' }, { created: '2025-11-30 10:00' }])
  assert.deepEqual(groups.map(g => [g.key, g.items.length]), [['2026-12-06', 2], ['2026-12-05', 1], ['2025-11-30', 1]])
  assert.equal(Fmt.dayTitle('2026-12-06', today), 'Bugün')
  assert.equal(Fmt.dayTitle('2026-12-05', today), 'Dün')
  assert.equal(Fmt.dayTitle('2026-12-01', today), '1 Aralık')
  assert.equal(Fmt.dayTitle('2025-11-30', today), '30 Kasım 2025')
})

test('the model follows the language', () => {
  assert.equal(Fmt.resolveModel('otomatik', 'en'), 'standart')
  assert.equal(Fmt.resolveModel('turbo', 'en'), 'turbo')
  assert.equal(Fmt.resolveModel('turbo', 'tr'), 'cokdilli')
})

test('voice name comes from the file name, on both path styles', () => {
  assert.equal(Fmt.suggestedVoiceName('C:\\Users\\a\\benim_sesim-2.wav'), 'Benim sesim 2')
  assert.equal(Fmt.suggestedVoiceName('/tmp/ışık.mp3'), 'Işık')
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
  applySetup(s, { step: 'deps', status: 'error', message: 'Ağ yok' }); assert.deepEqual(s.error, { step: 'deps', message: 'Ağ yok' })
  const skipped = applySetup(newSetup(), { step: 'all', status: 'skip' })
  assert.ok(skipped.skipped && skipped.states.verify === 'done')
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

test('sample state for screenshots is complete', () => {
  const s = sampleState(new Date(2026, 11, 6))
  assert.equal(s.history[0].created, '2026-12-06 17:42')
  assert.equal(s.parts.filter(p => p.status === 'hazir').length, s.works[0].ready)
})

test('release notes: the Turkish part is shown, notes without one are shown whole', () => {
  assert.equal(turkishNotes('- Emotions\n- Windows\n\n## Türkçe\n\n- Duygular\n- Windows\n'), '- Duygular\n- Windows')
  assert.equal(turkishNotes('Emotions\r\nTürkçe\r\nDuygular'), 'Duygular')
  assert.equal(turkishNotes(' - Duygular\n'), '- Duygular')
  assert.equal(turkishNotes(undefined), '')
})
