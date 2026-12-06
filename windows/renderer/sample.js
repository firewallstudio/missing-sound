// Sample state for the page screenshots (`APP_SHOTS=<dir> npm start`): no engine, no user data.
// What the engine would name (languages, models, emotions, errors) follows the app's language, like
// the Mac app's Snapshot.swift; what a user typed (voice, project and text names) stays as typed.
/* global L: from format.js, which the page loads before this file; the tests load it here */
if (typeof L === 'undefined' && typeof require === 'function') globalThis.L = require('./format.js').L

function sampleState(today = new Date()) {
  const day = offset => {
    const d = new Date(today.getFullYear(), today.getMonth(), today.getDate() - offset)
    return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
  }
  const entry = (file, title, voice, created, seconds, words) => ({
    file, path: `C:\\ornek\\${file}`, text_path: `C:\\ornek\\${file}.txt`, title, project: title, voice, voice_slug: voice ? 'anlatici' : '',
    lang: 'en', model: 'standart', seconds, words, seed: 0, created,
  })
  const part = (index, text, status, seconds = 0, error = '', style = '') => ({ index, text, pause: 220, status, seconds, path: status === 'hazir' ? `C:\\ornek\\${index}.wav` : '', error, style })
  const style = (key, name, seconds) => ({ key, name, seconds, file: `anlatici--${key}.wav`, path: `C:\\ornek\\anlatici--${key}.wav` })
  return {
    engineVersion: '1.2.0', deviceName: 'NVIDIA GeForce RTX 4070',
    languages: [{ code: 'en', name: L('English', 'İngilizce') }, { code: 'tr', name: L('Turkish', 'Türkçe') }, { code: 'de', name: L('German', 'Almanca') }],
    modelChoices: [{ key: 'otomatik', name: L('Automatic', 'Otomatik') }, { key: 'standart', name: L('Standard', 'Standart') }, { key: 'turbo', name: 'Turbo' }, { key: 'cokdilli', name: L('Multilingual', 'Çok dilli') }],
    voices: [
      { slug: 'anlatici', name: 'Anlatıcı', lang: 'en', note: L('Documentary tone', 'Belgesel tonu'), seconds: 18, created: `${day(3)} 10:12`, file: 'anlatici.wav', path: 'C:\\ornek\\anlatici.wav',
        styles: [style('mutlu', L('Happy', 'Mutlu'), 17), style('uzgun', L('Sad', 'Üzgün'), 21), style('heyecanli', L('Excited', 'Heyecanlı'), 15)] },
      { slug: 'benim-sesim', name: 'Benim sesim', lang: 'tr', note: '', seconds: 22, created: `${day(9)} 21:40`, file: 'benim-sesim.wav', path: 'C:\\ornek\\benim-sesim.wav' },
    ],
    history: [
      entry('a.wav', 'The lighthouse keeper', 'Anlatıcı', `${day(0)} 17:42`, 312, 780),
      entry('b.wav', 'Every morning he', '', `${day(0)} 11:05`, 48, 120),
      entry('c.wav', 'Bölüm 3', 'Anlatıcı', `${day(1)} 22:18`, 1445, 3615),
      entry('d.wav', 'Deneme', 'Benim sesim', `${day(6)} 09:30`, 21, 52),
    ],
    models: [
      { kind: 'standart', name: L('Standard (English)', 'Standart (İngilizce)'), downloaded: true, files_present: 5, files_total: 5, bytes_on_disk: 3.200e9, approx_bytes: 3.200e9 },
      { kind: 'turbo', name: L('Turbo (English, fast)', 'Turbo (İngilizce, hızlı)'), downloaded: false, files_present: 2, files_total: 6, bytes_on_disk: 1.100e9, approx_bytes: 4.000e9 },
      { kind: 'cokdilli', name: L('Multilingual (23 languages)', 'Çok dilli (23 dil)'), downloaded: false, files_present: 0, files_total: 6, bytes_on_disk: 0, approx_bytes: 3.200e9 },
    ],
    texts: ['Bölüm 1', 'Bölüm 2', 'Tanıtım'],
    works: [{ id: 'w1', title: 'The lighthouse keeper', created: `${day(0)} 17:42`, voice: 'Anlatıcı', voice_slug: 'anlatici', lang: 'en', model: 'standart',
              total: 6, ready: 4, failed: 1, seconds: 21, merged: '' }],
    workID: 'w1',
    parts: [
      part(0, 'The lighthouse keeper had not spoken to anyone in eleven days.', 'hazir', 5),
      part(1, 'Every morning he climbed the iron stairs, wiped the salt from the great lens, and wrote a single line in the logbook.', 'hazir', 9),
      part(2, 'On the twelfth day, a boat appeared on the horizon.', 'hazir', 4, '', 'heyecanli'),
      part(3, 'It was too small for the open sea, and it was coming straight for the rocks.', 'hata', 0, L('Not enough memory. Close other apps and regenerate this part.', 'Bellek yetmedi. Başka uygulamaları kapatıp bu parçayı yeniden üret.')),
      part(4, 'He lit the lamp early that evening.', 'hazir', 3, '', 'uzgun'),
      part(5, 'Nobody answered.', 'bekliyor'),
    ],
    project: 'The lighthouse keeper', voiceSlug: 'anlatici', lang: 'en', modelKey: 'otomatik',
    text: 'The lighthouse keeper had not spoken to anyone in eleven days.\n\nEvery morning he climbed the iron stairs, wiped the salt from the great lens, and wrote a single line in the logbook.\n\n[beat]\n\nOn the twelfth day, a boat appeared on the horizon.',
    textStats: { words: 46, chunks: 3, minutes: 0.3 },
  }
}

/// Release notes as GitHub hands them over: English first, then Turkish under the heading.
/// The pages show the half in the app's language (releaseNotes in format.js).
function sampleNotes() {
  return 'Parts page: fix a bad part and regenerate it.\nHistory folds by day.\n\n## Türkçe\n\nParçalar sayfası: hatalı parçayı düzeltip yeniden üret.\nGeçmiş günlere göre katlanır.'
}

if (typeof module !== 'undefined') module.exports = { sampleState, sampleNotes }
