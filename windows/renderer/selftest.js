// End-to-end check with the real engine (`APP_SELFTEST=1`, data in /tmp): the same steps a user
// takes on the pages, driven through the page's own functions. Results go to the terminal.
// The checks hold in both languages (APP_LANG=en, the default of tools/win-dev.sh, or APP_LANG=tr):
// they compare state and structure, never a text of one language.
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
    check('device name arrives', await until(() => S.deviceName, 120), statusLine())
    check('languages and models load', S.languages.length > 1 && S.models.length === 3, `${S.languages.length} / ${S.models.length}`)
    check('starts with no data', !S.history.length && !S.works.length && !S.voices.length)

    // Settings > General > Language: the window, the menu and the engine's names change at once, and back
    const first = Lang.current, other = first === 'en' ? 'tr' : 'en'
    const today = new Date(), todayKey = `${today.getFullYear()}-${String(today.getMonth() + 1).padStart(2, '0')}-${String(today.getDate()).padStart(2, '0')}`
    const seen = () => JSON.stringify({
      html: document.documentElement.lang, title: $('#title-generate').textContent, nav: $('#sidebar .nav span').textContent, button: $('#generate').textContent,
      placeholder: $('#project').placeholder, status: $('#sidebar .status span').textContent, project: S.project, day: Fmt.dayTitle(todayKey),
      languages: S.languages.map(l => l.name), choices: S.modelChoices.map(m => m.name), models: S.models.map(m => m.name), device: S.deviceName,
    })
    S.project = ProjectName.standard(); S.page = 'settings'; S.tab = 'general'; renderAll()
    const start = seen(), a = JSON.parse(start)
    const row = $('#app-lang')
    check('the app starts in the chosen language', S.info.lang === first && a.html === first && a.project === ProjectName.standard(first), start)
    check('Settings offers both languages by their own names', row && row.value === first && [...row.options].map(o => o.textContent).join() === Lang.all.map(l => Lang.names[l]).join())
    let answer = await setLanguage(other)
    const b = JSON.parse(seen())
    check('switching the language changes the visible texts', Lang.current === other && b.html === other && b.title !== a.title && b.nav !== a.nav
      && b.button !== a.button && b.status !== a.status && b.day !== a.day && $('#app-lang').value === other, seen())
    check('the menu follows the language', answer && answer.lang === other && answer.menu.includes(ProjectName.standard(other)) && !answer.menu.includes(ProjectName.standard(first)), JSON.stringify(answer))
    check('the unnamed project follows the language', b.project === ProjectName.standard(other) && b.placeholder === b.project && newJob().project === '', b.project)
    check("the engine's language and model names follow the language", b.languages.length === a.languages.length && b.languages.join() !== a.languages.join()
      && b.choices.join() !== a.choices.join() && b.models.length === 3 && b.models.join() !== a.models.join(), seen())
    check('the engine still answers after the switch', S.phase === 'ready' && !S.alert, S.alert && S.alert.text)
    answer = await setLanguage(first)
    check('switching back restores the first language', seen() === start && answer.menu.includes(ProjectName.standard(first)), seen())
    S.page = 'generate'; renderAll()

    S.text = 'Hello there my friend. This is a short test.\n\nIt has two parts.'
    S.project = ProjectName.standard(); S.lang = 'en'; S.modelKey = 'otomatik'; S.voiceSlug = ''
    S.settings.auto_merge = false; S.settings.max_chars = 100
    renderGenerate(); generate()
    check('model is installed (no download question)', !S.download, 'the standard model is missing in APP_MODELS')
    if (S.download) throw new Error('no model')
    check('generation starts', await until(() => S.generation, 10))
    check('parts arrive on Parts', await until(() => !S.generation && S.page === 'parts' && S.parts.length > 0, 900), S.alert && S.alert.text)
    check('every part has audio', S.parts.length >= 2 && S.parts.every(p => p.status === 'hazir' && p.seconds > 0), JSON.stringify(S.parts.map(p => p.status)))
    check('title is the first words', work() && work().title === 'Hello there my', work() && work().title)
    check('nothing in History before merging', S.history.length === 0)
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
    check('merge adds one entry to History', S.history.length === 1 && S.page === 'history', S.alert && S.alert.text)
    const e = S.history[0] || {}
    check('entry has the title', e.title === 'Hello there my', e.title)
    check('entry is in the player', S.player && S.player.file === e.file)
    check('the audio file plays', await until(() => $('#audio').duration > 1, 15), $('#audio').error && $('#audio').error.message)
    check('day group is drawn', document.querySelectorAll('#history .day').length === 1 && $('#history .day span').textContent === Fmt.dayTitle(todayKey))
    check('work is marked merged', work() && work().merged)

    await call('history.remove', { file: e.file }); await call('works.remove', { id: S.workID })
    await reload('history'); await reload('works')

    // Emotions: a recording under a voice, split without generating, an emotion on one part, then generate
    const tone = async base => {   // a voice-like test recording: harmonics with a slow rise and fall
      const rateHz = 24000, data = new Float32Array(rateHz * 10)
      for (let i = 0; i < data.length; i++) {
        const t = i / rateHz, f = base * (1 + 0.08 * Math.sin(2 * Math.PI * 0.7 * t))
        data[i] = 0.3 * (0.5 + 0.5 * Math.sin(2 * Math.PI * 3 * t)) * (Math.sin(2 * Math.PI * f * t) + 0.5 * Math.sin(4 * Math.PI * f * t) + 0.25 * Math.sin(6 * Math.PI * f * t))
      }
      return studio.saveRecording(encodeWav([data], rateHz))
    }
    S.page = 'voices'; openVoiceForm(await tone(140))
    S.voiceForm.name = 'Emotion test'
    await saveVoice()
    const voice = S.voices.find(v => v.name === 'Emotion test')
    check('a voice is added', voice && S.voiceSlug === voice.slug && voice.styles.length === 0, S.voiceForm && S.voiceForm.error)
    if (!voice) throw new Error('no voice')
    openVoiceForm(null, voice)
    check('the emotion form opens for that voice', S.voiceForm.styleOf.slug === voice.slug && $('#voice-card h3').textContent.endsWith('· Emotion test') && !$('#vf-lang'))
    setVoiceFile(await tone(220))
    check('the file does not name the emotion', S.voiceForm.name === '')
    const emotion = S.styleSuggestions[0]   // the engine's first suggestion, in the app's language
    check('emotion suggestions are offered', emotion && document.querySelectorAll('#voice-card .suggest button').length === S.styleSuggestions.length)
    ACTIONS['vf-suggest']({ name: emotion })
    await saveVoice()
    const styled = S.voices.find(v => v.slug === voice.slug)
    const key = ((styled.styles || [])[0] || {}).key
    check('the emotion is saved under the voice', !S.voiceForm && styled.styles.length === 1 && styled.styles[0].name === emotion && key, S.voiceForm && S.voiceForm.error)
    check('its chip is drawn', document.querySelectorAll('#voices .chip').length === 1)

    S.page = 'generate'; S.project = 'Emotion trial'; S.text = 'This line is plain.\n\nThis line is happy.'
    renderAll()
    await split()
    check('splitting opens the parts without generating', !S.generation && S.page === 'parts' && S.parts.length === 2
      && S.parts.every(p => p.status === 'bekliyor') && work().title === 'Emotion trial' && !S.history.length, S.alert && S.alert.text)
    check('each part offers the emotions', document.querySelectorAll('#parts select.style').length === 2 && workStyles().length === 1)
    check('the button offers to generate everything', $('[data-act="generate-missing"]') && $('[data-act="generate-missing"]').textContent === L('Generate', 'Üret'))
    await setStyle(1, key)
    check('a part takes an emotion', S.parts[1].style === key && $('#parts .part[data-index="1"] select.style').value === key)
    let said = ''
    const plain = handle
    handle = (name, b) => { if (name === 'generate.log' && String(b.line).includes(`· ${emotion} ·`)) said = b.line; plain(name, b) }
    await generateMissing()
    check('generation of the split work starts', await until(() => S.generation, 10))
    check('both parts are generated', await until(() => !S.generation && S.parts.length === 2 && S.parts.every(p => p.status === 'hazir'), 600), S.alert && S.alert.text)
    handle = plain
    check('the happy part used the emotion recording', said.endsWith('This line is happy.'), said)
    await setStyle(1, '')
    check('changing the emotion asks for that part again', S.parts[1].status === 'bekliyor' && S.parts[0].status === 'hazir' && !canMerge())
    await call('voices.remove_style', { slug: voice.slug, style: key }); await call('works.remove', { id: S.workID }); await call('voices.remove', { slug: voice.slug })
    await reload('voices')
    await reload('history'); await reload('works')
    check('deleting leaves nothing', !S.history.length && !S.works.length)
  } catch (err) {
    check('self-test ran to the end', false, err.message || err)
  }
  studio.selfTestDone(results)
}
