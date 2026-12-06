// End-to-end check with the real engine (`APP_SELFTEST=1`, data in /tmp): the same steps a user
// takes on the pages, driven through the page's own functions. Results go to the terminal.
async function selfTest() {
  const results = []
  const check = (name, ok, detail = '') => results.push({ name, ok: !!ok, detail: ok ? '' : String(detail) })
  const until = async (test, seconds) => {
    const end = Date.now() + seconds * 1000
    while (Date.now() < end) { if (test()) return true; await new Promise(r => setTimeout(r, 250)) }
    return false
  }
  try {
    check('engine starts', await until(() => S.phase === 'ready' || S.phase === 'failed', 600) && S.phase === 'ready', S.failure || S.phase)
    if (S.phase !== 'ready') throw new Error('no engine')
    check('device name arrives', await until(() => S.deviceName, 120), S.statusLine)
    check('languages and models load', S.languages.length > 1 && S.models.length === 3, `${S.languages.length} / ${S.models.length}`)
    check('starts with no data', !S.history.length && !S.works.length && !S.voices.length)

    S.text = 'Hello there my friend. This is a short test.\n\nIt has two parts.'
    S.project = 'Seslendirme'; S.lang = 'en'; S.modelKey = 'otomatik'; S.voiceSlug = ''
    S.settings.auto_merge = false; S.settings.max_chars = 100
    renderGenerate(); generate()
    check('model is installed (no download question)', !S.download, 'the standard model is missing in APP_MODELS')
    if (S.download) throw new Error('no model')
    check('generation starts', await until(() => S.generation, 10))
    check('parts arrive on Parçalar', await until(() => !S.generation && S.page === 'parts' && S.parts.length > 0, 900), S.alert && S.alert.text)
    check('every part has audio', S.parts.length >= 2 && S.parts.every(p => p.status === 'hazir' && p.seconds > 0), JSON.stringify(S.parts.map(p => p.status)))
    check('title is the first words', work() && work().title === 'Hello there my', work() && work().title)
    check('nothing in Geçmiş before merging', S.history.length === 0)
    check('rows are drawn', document.querySelectorAll('#parts .part').length === S.parts.length)
    check('merge is possible', canMerge())

    const before = S.parts[1].seconds
    S.drafts[1] = 'It has two parts, and this one is longer than before.'
    renderParts()
    check('edited part blocks merge', !canMerge() && isEdited(S.parts[1]))
    await regenerate(1)
    check('edited part is generated again', await until(() => !S.generation && S.parts[1] && S.parts[1].status === 'hazir' && S.parts[1].text.includes('longer'), 600), S.alert && S.alert.text)
    check('its audio changed', S.parts[1].seconds !== before, `${before} → ${S.parts[1].seconds}`)

    await merge()
    check('merge adds one entry to Geçmiş', S.history.length === 1 && S.page === 'history', S.alert && S.alert.text)
    const e = S.history[0] || {}
    check('entry has the title', e.title === 'Hello there my', e.title)
    check('entry is in the player', S.player && S.player.file === e.file)
    check('the audio file plays', await until(() => $('#audio').duration > 1, 15), $('#audio').error && $('#audio').error.message)
    check('day group is drawn', document.querySelectorAll('#history .day').length === 1 && $('#history .day span').textContent === 'Bugün')
    check('work is marked merged', work() && work().merged)

    await call('history.remove', { file: e.file }); await call('works.remove', { id: S.workID })
    await reload('history'); await reload('works')
    check('deleting leaves nothing', !S.history.length && !S.works.length)
  } catch (err) {
    check('self-test ran to the end', false, err.message || err)
  }
  studio.selfTestDone(results)
}
