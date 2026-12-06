"""Engine tests.

Fast tests need no model:             pytest engine/tests
Tests that need a model (slow):       SES_TEST_MODEL=1 pytest engine/tests

Every test starts in English (the default). Tests that check the Turkish wording switch with
i18n.set_lang("tr") or start the engine with SES_LANG=tr.
"""
import json
import os
import subprocess
import sys
from pathlib import Path

import numpy as np
import pytest
import soundfile as sf

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from client import Engine  # noqa: E402

SLOW = pytest.mark.skipif(os.environ.get("SES_TEST_MODEL") != "1", reason="needs a model (SES_TEST_MODEL=1)")


def make_wav(path: Path, seconds: float = 8.0, sr: int = 24000) -> Path:
    t = np.linspace(0, seconds, int(sr * seconds), endpoint=False)
    y = 0.3 * np.sin(2 * np.pi * 180 * t) * (0.6 + 0.4 * np.sin(2 * np.pi * 3 * t))
    sf.write(str(path), y.astype(np.float32), sr)
    return path


@pytest.fixture(autouse=True)
def english(monkeypatch):
    """Every test starts in the default language, whatever the shell or the test before it set."""
    from ses_engine import i18n
    monkeypatch.delenv("SES_LANG", raising=False)
    i18n.set_lang("en")
    yield i18n
    i18n.set_lang("en")


@pytest.fixture()
def engine(tmp_path):
    e = Engine(str(tmp_path / "veri"))
    yield e
    e.close()


# ---------------- text splitting (direct) ----------------
def test_chunker_keeps_initials_and_abbreviations(tmp_path, monkeypatch):
    monkeypatch.setenv("SES_KLASOR", str(tmp_path))
    from ses_engine import core
    text = "F. Lee Bailey asked him. O.J. Simpson said no. The L.A.P.D. would not say. Dr. Lee agreed!"
    sentences = core.split_sentences(text)
    assert sentences == ["F. Lee Bailey asked him.", "O.J. Simpson said no.",
                         "The L.A.P.D. would not say.", "Dr. Lee agreed!"]


def test_chunker_pauses_and_directions(tmp_path, monkeypatch):
    monkeypatch.setenv("SES_KLASOR", str(tmp_path))
    from ses_engine import core
    script = "## Başlık\n\n[No music]\n\nBir. İki!\n\n[beat]\n\nÜç.\n\n\nDört.\n\nBeş."
    items = core.parse_script(script, 280, True)
    assert items == [("Bir. İki!", "uzun"), ("Üç.", "uzun"), ("Dört.", "paragraf"), ("Beş.", "son")]
    assert [c for c, _ in core.parse_script("# Okunur mu", 280, False)] == ["# Okunur mu"]


def test_chunker_respects_max_chars(tmp_path, monkeypatch):
    monkeypatch.setenv("SES_KLASOR", str(tmp_path))
    from ses_engine import core
    long = ("Bu çok uzun bir cümle, virgüllerle devam ediyor; noktalı virgül de var, " * 8).strip() + "."
    items = core.parse_script(long, 120, True)
    assert len(items) > 3 and all(len(c) <= 120 for c, _ in items)
    assert " ".join(c for c, _ in items) == long


# ---------------- works / parts (with a fake engine, no model needed) ----------------
class FakeEngine:
    """Stands in for Chatterbox: makes a short tone for each part; fails on the parts asked for."""
    sr = 24000

    def __init__(self, fail=None):
        self.fail = fail or (lambda text, attempt: None)
        self.attempts = {}
        self.on_cpu = False

    def load(self, kind):
        return self

    def set_voice(self, ref_path, exaggeration):
        self.voice = ref_path

    def move_to_cpu(self):
        self.on_cpu = True

    def synth(self, text, lang, p):
        n = self.attempts[text] = self.attempts.get(text, 0) + 1
        self.said = getattr(self, "said", []) + [(text, getattr(self, "voice", None))]
        exc = self.fail(text, n)
        if exc is not None and not self.on_cpu:
            raise exc
        t = np.linspace(0, 0.5, 12000, endpoint=False)
        return (0.3 * np.sin(2 * np.pi * 220 * t)).astype(np.float32)


@pytest.fixture()
def studio(tmp_path, monkeypatch):
    monkeypatch.setenv("SES_KLASOR", str(tmp_path))
    from ses_engine import core, works
    for name in ("OUT", "CACHE", "VOICES"):
        d = tmp_path / name
        d.mkdir()
        monkeypatch.setattr(core, name, d)
    monkeypatch.setattr(core, "HISTORY_DB", tmp_path / "OUT" / "gecmis.json")
    monkeypatch.setattr(core, "VOICE_DB", tmp_path / "VOICES" / "sesler.json")
    monkeypatch.setattr(works, "WORKS", tmp_path / "calismalar")
    return core, works


def run(works, job):
    events = list(works.run_generation(job))
    return events, [e for e in events if e[0] == "done"][-1][1]


def test_parts_wait_for_manual_merge_and_can_be_fixed(studio, monkeypatch, english):
    core, works = studio
    monkeypatch.setattr(core, "ENGINE", FakeEngine())
    text = "The first part here.\n\nSecond part is wrong.\n\n\nThird part ends."
    events, done = run(works, dict(text=text, lang="en", model="standart"))
    assert done["entry"] is None and (done["ready"], done["total"], done["failed"]) == (3, 3, 0)
    assert core.list_history() == []                       # not in history before merging
    work = works.get_work(done["work"])
    assert work["title"] == "The first part" and [p["status"] for p in work["parts"]] == ["hazir"] * 3
    assert [p["pause"] for p in work["parts"]] == ["paragraf", "uzun", "son"]
    assert [w["id"] for w in works.list_works()] == [work["id"]]

    # fix the text of the second part: its audio goes, merging is refused
    old_path = work["parts"][1]["path"]
    part = works.set_text(work["id"], 1, "  Second part is   right. ")
    assert part["status"] == "bekliyor" and part["text"] == "Second part is right." and not Path(old_path).exists()
    with pytest.raises(core.StudioError) as err:
        works.merge(work["id"])
    assert str(err.value) == "1 part not ready (first: 2). Generate it first."
    with pytest.raises(core.StudioError, match="cannot be empty"):
        works.set_text(work["id"], 0, "  ")
    english.set_lang("tr")                                  # the Turkish wording is what it always was
    with pytest.raises(core.StudioError) as err:
        works.merge(work["id"])
    assert str(err.value) == "1 parça hazır değil (ilk: 2). Önce onları üret."
    with pytest.raises(core.StudioError) as err:
        works.set_text(work["id"], 0, "  ")
    assert str(err.value) == "Parçanın metni boş olamaz."
    english.set_lang("en")

    # only that part is generated again
    events, done = run(works, dict(work=work["id"]))
    assert [e[2]["index"] for e in events if e[0] == "part"] == [1] and done["ready"] == 3

    entry = works.merge(work["id"])
    assert entry["title"] == "The first part" and entry["words"] == 11 and entry["work"] == work["id"]
    # 3 x 0.5 s of audio + 550 + 1100 + 300 ms of pauses (tidy trims a little from start/end)
    assert 3.0 < entry["seconds"] < 3.6
    assert "Second part is right." in Path(entry["text_path"]).read_text(encoding="utf-8")
    assert core.list_history()[0]["title"] == "The first part"
    assert works.get_work(work["id"])["merged"] == entry["file"]


def test_failed_part_does_not_stop_the_rest(studio, monkeypatch):
    core, works = studio
    monkeypatch.setattr(core, "ENGINE", FakeEngine(lambda t, n: ValueError("bozuk") if "two" in t else None))
    events, done = run(works, dict(text="Part one.\n\nPart two.\n\nPart three.", lang="en"))
    assert (done["ready"], done["failed"], done["total"]) == (2, 1, 3)
    parts = works.get_work(done["work"])["parts"]
    assert [p["status"] for p in parts] == ["hazir", "hata", "hazir"] and "bozuk" in parts[1]["error"]

    # pick one part and generate it again (ignores the cache)
    monkeypatch.setattr(core, "ENGINE", FakeEngine())
    events, done = run(works, dict(work=done["work"], parts=[1]))
    assert done["ready"] == 3 and done["failed"] == 0


def test_out_of_memory_retries_then_moves_to_cpu(studio, monkeypatch, english):
    core, works = studio
    oom = RuntimeError("MPS backend out of memory (MPS allocated: 25.02 GB)")
    monkeypatch.setattr(core, "_DEVICE", "mps")
    once = FakeEngine(lambda t, n: oom if n == 1 else None)          # works on the second try
    monkeypatch.setattr(core, "ENGINE", once)
    events, done = run(works, dict(text="Only part.", lang="en"))
    assert done["ready"] == 1 and not once.on_cpu
    assert any(e[1] == "Memory is full, freeing it and trying again." for e in events if e[0] == "log")

    english.set_lang("tr")
    monkeypatch.setattr(core, "ENGINE", FakeEngine(lambda t, n: oom if n == 1 else None))
    events, done = run(works, dict(text="Turkish part.", lang="en"))
    logs = [e[1] for e in events if e[0] == "log"]
    assert "Bellek doldu, boşaltılıp tekrar deneniyor." in logs and "Model yükleniyor: İngilizce Standart." in logs
    assert any(line.startswith("Model hazır (0 sn). Ses: Hazır ses. Parça sayısı: 1.") for line in logs)
    english.set_lang("en")

    always = FakeEngine(lambda t, n: oom)                             # never works: switches to the CPU
    monkeypatch.setattr(core, "ENGINE", always)
    events, done = run(works, dict(text="Another part.", lang="en"))
    assert done["ready"] == 1 and always.on_cpu


def test_auto_merge_and_default_title(studio, monkeypatch):
    core, works = studio
    monkeypatch.setattr(core, "ENGINE", FakeEngine())
    text = "## Bölüm 1\n\n“Merhaba, dünya!” dedi adam."
    events, done = run(works, dict(text=text, lang="tr", project="Seslendirme", auto_merge=True))
    assert done["entry"]["title"] == "Merhaba, dünya!” dedi" or done["entry"]["title"].startswith("Merhaba, dünya")
    assert Path(done["entry"]["text_path"]).read_text(encoding="utf-8") == text   # with no edits the text is kept as is
    events, done = run(works, dict(text=text, lang="tr", project="Kitabım", auto_merge=True))
    assert done["entry"]["title"] == "Kitabım"
    # old record: project name "Seslendirme", name from the first words of the text
    old = core.OUT / "seslendirme_20250101-101010.wav"
    sf.write(str(old), np.zeros(2400, dtype=np.float32), 24000)
    old.with_suffix(".txt").write_text("Bir varmış bir yokmuş, evvel zaman içinde.", encoding="utf-8")
    assert {h["title"] for h in core.list_history()} >= {"Bir varmış bir"}


def test_split_first_then_choose_an_emotion_per_part(studio, monkeypatch, tmp_path):
    core, works = studio
    fake = FakeEngine()
    monkeypatch.setattr(core, "ENGINE", fake)
    voice = core.add_voice("Anlatıcı", str(make_wav(tmp_path / "ana.wav")), "en")
    assert voice["styles"] == []
    voice = core.add_style(voice["slug"], "Mutlu", str(make_wav(tmp_path / "mutlu.wav", 9.0)))
    happy = voice["styles"][0]
    assert (happy["key"], happy["name"], happy["seconds"]) == ("mutlu", "Mutlu", 9.0) and Path(happy["path"]).exists()
    with pytest.raises(core.StudioError):
        core.add_style(voice["slug"], "Kısa", str(make_wav(tmp_path / "kisa.wav", 2.0)))

    # Splitting does not generate: the parts wait, nothing is read aloud
    work = works.prepare(dict(text="One is plain.\n\nTwo is happy.\n\nThree is plain.", voice=voice["slug"], lang="en", model="standart"))
    wid = work["id"]
    assert [p["status"] for p in work["parts"]] == ["bekliyor"] * 3 and not getattr(fake, "said", [])
    assert [p["style"] for p in work["parts"]] == ["", "", ""]

    assert works.set_style(wid, 1, "mutlu")["style"] == "mutlu"
    with pytest.raises(core.StudioError):
        works.set_style(wid, 1, "yok")
    _, done = run(works, dict(work=wid))
    assert (done["ready"], done["total"]) == (3, 3)
    used = {text: Path(ref).name for text, ref in fake.said}
    assert used["One is plain."] == used["Three is plain."] == "anlatici.wav"
    assert used["Two is happy."] == Path(happy["path"]).name

    # Changing the emotion deletes the part's audio; only that part is generated again
    assert works.set_style(wid, 1, "")["status"] == "bekliyor"
    fake.said = []
    run(works, dict(work=wid))
    assert [(t, Path(r).name) for t, r in fake.said] == [("Two is happy.", "anlatici.wav")]

    # Deleted emotion recording: the part is read with the main voice, the job does not stop
    works.set_style(wid, 2, "mutlu")
    assert core.remove_style(voice["slug"], "mutlu")["styles"] == [] and not Path(happy["path"]).exists()
    fake.said = []
    events, done = run(works, dict(work=wid, fresh=True))     # the cache has one generated with the main voice
    assert done["ready"] == 3 and Path(fake.said[0][1]).name == "anlatici.wav"
    assert any("emotion recording deleted, main voice" in e[1] for e in events if e[0] == "log")

    # Deleting the voice removes its emotion recordings too
    core.add_style(voice["slug"], "Sakin", str(make_wav(tmp_path / "sakin.wav")))
    core.remove_voice(voice["slug"])
    assert not list(core.VOICES.glob("*.wav"))


# ---------------- language (English by default, Turkish on request) ----------------
def test_language_comes_from_the_environment(monkeypatch):
    import importlib
    from ses_engine import i18n
    try:
        for value, want in (("tr", "tr"), (" TR ", "tr"), ("en", "en"), ("de", "en"), ("", "en"), (None, "en")):
            if value is None:
                monkeypatch.delenv("SES_LANG", raising=False)
            else:
                monkeypatch.setenv("SES_LANG", value)
            importlib.reload(i18n)
            assert i18n.lang() == want and i18n.t("Voice", "Ses") == ("Ses" if want == "tr" else "Voice")
    finally:
        monkeypatch.delenv("SES_LANG", raising=False)
        importlib.reload(i18n)
    assert i18n.set_lang("tr") == "tr" and i18n.t("Voice", "Ses") == "Ses"
    with pytest.raises(ValueError):
        i18n.set_lang("de")
    assert i18n.lang() == "tr"                               # a refused code changes nothing


def test_errors_and_names_in_both_languages(studio, english):
    core, works = studio
    with pytest.raises(core.StudioError) as err:
        core.add_voice(" ", "", "en")
    assert str(err.value) == "Give the voice a name."
    with pytest.raises(core.StudioError) as err:
        works.get_work("yok")
    assert str(err.value) == "Work not found."
    assert core.style_suggestions() == ["Happy", "Sad", "Angry", "Excited", "Calm", "Whisper"]
    assert core.model_choices() == [("otomatik", "Automatic"), ("standart", "Standard (English)"),
                                    ("turbo", "Turbo (English, fast)"), ("cokdilli", "Multilingual (23 languages)")]
    assert core.model_names()["cokdilli"] == "Multilingual (23 languages)"
    assert (core.language_names()["tr"], core.language_names()["de"]) == ("Turkish", "German")
    assert (core.fmt_time(5), core.fmt_time(125)) == ("5 s", "2 min 05 s")

    english.set_lang("tr")
    with pytest.raises(core.StudioError) as err:
        core.add_voice(" ", "", "en")
    assert str(err.value) == "Sese bir isim ver."
    with pytest.raises(core.StudioError) as err:
        works.get_work("yok")
    assert str(err.value) == "Çalışma bulunamadı."
    assert core.style_suggestions() == ["Mutlu", "Üzgün", "Kızgın", "Heyecanlı", "Sakin", "Fısıltı"]
    assert core.model_choices() == [("otomatik", "Otomatik"), ("standart", "İngilizce - Standart"),
                                    ("turbo", "İngilizce - Turbo (hızlı)"), ("cokdilli", "Çok dilli (23 dil)")]
    assert core.model_names() == {"standart": "İngilizce Standart", "turbo": "İngilizce Turbo", "cokdilli": "Çok dilli"}
    assert (core.language_names()["tr"], core.language_names()["de"]) == ("Türkçe", "Almanca")
    assert (core.fmt_time(5), core.fmt_time(125)) == ("5 sn", "2 dk 05 sn")
    assert set(core.LANG_EN) == set(core.LANG_TR)            # the codes are data: the same in both


def test_default_project_name_gets_the_first_words_in_both_languages(studio, monkeypatch, english):
    core, works = studio
    monkeypatch.setattr(core, "ENGINE", FakeEngine())
    text = "Once upon a time there was a voice."
    for lang in ("en", "tr"):
        english.set_lang(lang)
        for project in ("", "Voiceover", "Seslendirme"):     # both default names count in both languages
            assert works.prepare(dict(text=text, project=project))["title"] == "Once upon a"
        assert works.prepare(dict(text=text, project="My Book"))["title"] == "My Book"
    # history records made under a default name: the first words of their text
    for stem in ("voiceover_20250101-101010", "seslendirme_20250101-101011"):
        sf.write(str(core.OUT / f"{stem}.wav"), np.zeros(2400, dtype=np.float32), 24000)
        (core.OUT / f"{stem}.txt").write_text("Long ago, far away.", encoding="utf-8")
    sf.write(str(core.OUT / "voiceover_20250101-101012.wav"), np.zeros(2400, dtype=np.float32), 24000)   # no text file
    assert sorted(h["title"] for h in core.list_history()) == ["Long ago, far", "Long ago, far", "voiceover"]
    # with nothing to take words from, the name is the default of the current language
    assert works.title_from("...") == "Seslendirme"
    english.set_lang("en")
    assert works.title_from("...") == "Voiceover"


def test_built_in_voice_is_named_in_the_current_language(studio, monkeypatch, english):
    core, works = studio
    monkeypatch.setattr(core, "ENGINE", FakeEngine())
    events, done = run(works, dict(text="No cloned voice here.", lang="en", auto_merge=True))
    assert done["entry"]["voice"] == "Built-in voice" and done["entry"]["voice_slug"] == ""
    assert works.get_work(done["work"])["voice"] == "Built-in voice"
    assert core.list_history()[0]["voice"] == "Built-in voice"
    assert json.loads(core.HISTORY_DB.read_text(encoding="utf-8"))[0]["voice"] == "Hazır ses"   # stored as before
    english.set_lang("tr")
    assert works.get_work(done["work"])["voice"] == "Hazır ses" and core.list_history()[0]["voice"] == "Hazır ses"


def test_language_over_the_protocol(tmp_path):
    e = Engine(str(tmp_path / "veri"), env={"SES_LANG": "tr"})
    try:
        assert e.ready["lang"] == "tr"
        opts = e.call("options")
        assert opts["lang"] == "tr" and opts["styles"][0] == "Mutlu"
        assert {x["code"]: x["name"] for x in opts["languages"]}["en"] == "İngilizce"
        assert [m["name"] for m in opts["models"]] == ["Otomatik", "İngilizce - Standart", "İngilizce - Turbo (hızlı)",
                                                       "Çok dilli (23 dil)"]
        assert [m["name"] for m in e.call("models.status")] == ["İngilizce Standart", "İngilizce Turbo", "Çok dilli"]
        with pytest.raises(RuntimeError, match="^Seslendirilecek metin yok.$"):
            e.call("generate.start", text="  ")
        with pytest.raises(RuntimeError, match="^Bilinmeyen yöntem: yok.boyle$"):
            e.call("yok.boyle")

        assert e.call("language.set", lang="en") == {"lang": "en"}
        opts = e.call("options")
        assert opts["lang"] == "en" and opts["styles"] == ["Happy", "Sad", "Angry", "Excited", "Calm", "Whisper"]
        assert {x["code"]: x["name"] for x in opts["languages"]}["tr"] == "Turkish"
        assert [(m["key"], m["name"]) for m in opts["models"]] == [
            ("otomatik", "Automatic"), ("standart", "Standard (English)"), ("turbo", "Turbo (English, fast)"),
            ("cokdilli", "Multilingual (23 languages)")]
        assert [(m["kind"], m["name"]) for m in e.call("models.status")] == [
            ("standart", "Standard (English)"), ("turbo", "Turbo (English, fast)"),
            ("cokdilli", "Multilingual (23 languages)")]
        with pytest.raises(RuntimeError, match="^There is no text to read aloud.$"):
            e.call("generate.start", text="  ")

        for bad in ("de", "", None, 5):                      # refused as a user error, the language stays
            with pytest.raises(RuntimeError, match='The language must be "en" or "tr".'):
                e.call("language.set", lang=bad)
            assert e.last_error["kind"] == "user"
        assert e.call("options")["lang"] == "en"
        assert e.call("language.set", lang="tr") == {"lang": "tr"}
        with pytest.raises(RuntimeError, match='Dil "en" ya da "tr" olmalı.'):
            e.call("language.set", lang="xx")
    finally:
        e.close()


def test_unknown_language_in_the_environment_means_english(tmp_path):
    e = Engine(str(tmp_path / "veri"), env={"SES_LANG": "klingon"})
    try:
        assert e.ready["lang"] == "en" and e.call("options")["lang"] == "en"
    finally:
        e.close()


def test_usage_text_in_both_languages():
    def usage(lang):
        r = subprocess.run([sys.executable, "-m", "ses_engine", "nope"], cwd=str(Path(__file__).resolve().parent.parent),
                           env={**os.environ, "SES_LANG": lang}, capture_output=True, text=True, encoding="utf-8")
        return r.returncode, r.stderr.strip()
    assert usage("en") == (2, "Usage: python -m ses_engine [serve|version]")
    assert usage("tr") == (2, "Kullanım: python -m ses_engine [serve|version]")


@pytest.mark.skipif(os.name == "nt", reason="bootstrap.sh is the macOS and Linux setup")
def test_bootstrap_messages_follow_the_language(tmp_path):
    script = Path(__file__).resolve().parent.parent / "bootstrap.sh"
    blocked = tmp_path / "a-file"
    blocked.write_text("x")
    runtime = str(blocked / "runtime")                       # a folder cannot be made under a file: the first step fails

    def first_line(lang):
        env = {k: v for k, v in os.environ.items() if k != "SES_LANG"}
        if lang:
            env["SES_LANG"] = lang
        r = subprocess.run(["bash", str(script), runtime], env=env, capture_output=True, text=True, encoding="utf-8")
        return r.returncode, json.loads(r.stdout.splitlines()[0])
    assert first_line("") == (1, {"step": "uv", "status": "error", "message": f"Could not create the folder: {runtime}"})
    assert first_line("xx")[1]["message"] == f"Could not create the folder: {runtime}"
    assert first_line("tr") == (1, {"step": "uv", "status": "error", "message": f"Klasör oluşturulamadı: {runtime}"})


def test_gpu_memory_is_capped(studio):
    core, _ = studio
    if sys.platform == "darwin":
        high = float(os.environ["PYTORCH_MPS_HIGH_WATERMARK_RATIO"])
        assert 0.1 <= high <= 1.0 and float(os.environ["PYTORCH_MPS_LOW_WATERMARK_RATIO"]) < high


# ---------------- protocol ----------------
def test_ready_options_and_errors(engine):
    assert engine.ready["event"] == "ready" and engine.ready["engine_version"]
    opts = engine.call("options")
    assert {"en", "tr"} <= {lang["code"] for lang in opts["languages"]} and len(opts["languages"]) == 23
    assert [m["key"] for m in opts["models"]] == ["otomatik", "standart", "turbo", "cokdilli"]
    with pytest.raises(RuntimeError, match="Unknown method: yok.boyle"):
        engine.call("yok.boyle")
    assert engine.last_error["kind"] == "internal"
    with pytest.raises(RuntimeError, match="There is no text to read aloud."):
        engine.call("generate.start", text="  ")
    assert engine.last_error["kind"] == "user"


def test_text_stats(engine):
    r = engine.call("text.stats", text="Bir cümle. İki cümle.\n\nYeni paragraf burada.")
    assert r["words"] == 7 and r["chunks"] == 2


def test_voice_add_list_remove(engine, tmp_path):
    ref = make_wav(tmp_path / "ref.wav", 8.0)
    v = engine.call("voices.add", name="Benim Sesim", path=str(ref), lang="en", note="deneme")
    assert v["slug"] == "benim-sesim" and 7.5 <= v["seconds"] <= 8.1 and Path(v["path"]).exists()
    listed = engine.call("voices.list")
    assert [x["name"] for x in listed] == ["Benim Sesim"] and listed[0]["note"] == "deneme"
    with pytest.raises(RuntimeError, match="too short"):
        engine.call("voices.add", name="Kısa", path=str(make_wav(tmp_path / "short.wav", 2.0)), lang="en")
    with pytest.raises(RuntimeError, match="Give the voice a name."):
        engine.call("voices.add", name=" ", path=str(ref), lang="en")
    assert engine.call("voices.remove", slug="benim-sesim")["name"] == "Benim Sesim"
    assert engine.call("voices.list") == [] and not Path(v["path"]).exists()


def test_voice_long_reference_is_trimmed(engine, tmp_path):
    v = engine.call("voices.add", name="Uzun", path=str(make_wav(tmp_path / "long.wav", 55.0)), lang="tr")
    assert v["seconds"] == 40.0 and v["lang"] == "tr"


def test_texts_roundtrip(engine):
    assert engine.call("texts.save", name="OJ Simpson VO", text="Merhaba dünya.")["name"] == "OJ Simpson VO"
    assert engine.call("texts.list") == ["OJ Simpson VO"]
    assert engine.call("texts.load", name="OJ Simpson VO")["text"] == "Merhaba dünya."
    assert engine.call("texts.remove", name="OJ Simpson VO") is True
    assert engine.call("texts.list") == []


def test_settings_roundtrip(engine):
    s = engine.call("settings.get")
    assert s["lang"] == "en" and s["max_chars"] == 280
    s2 = engine.call("settings.set", lang="tr", seed=7, bilinmeyen=1)
    assert s2["lang"] == "tr" and s2["seed"] == 7 and "bilinmeyen" not in s2
    assert engine.call("settings.get")["lang"] == "tr"


def test_history_and_import_from_old_folder(engine, tmp_path):
    old = tmp_path / "eski"
    for d in ("sesler", "metinler", "ciktilar"):
        (old / d).mkdir(parents=True)
    make_wav(old / "sesler" / "ahmet.wav", 9.0)
    (old / "sesler" / "sesler.json").write_text(json.dumps(
        {"ahmet": {"name": "Ahmet", "file": "ahmet.wav", "lang": "en", "note": "", "seconds": 9.0, "created": "2026-12-04 16:00"}}))
    (old / "metinler" / "Deneme.txt").write_text("Eski metin.", encoding="utf-8")
    make_wav(old / "ciktilar" / "proje_20261204-160000.wav", 3.0)
    (old / "ciktilar" / "proje_20261204-160000.txt").write_text("Üretilen metin.", encoding="utf-8")
    make_wav(old / "ciktilar" / "kayitsiz_20261204-150000.wav", 2.0)
    (old / "ciktilar" / "gecmis.json").write_text(json.dumps(
        [{"file": "proje_20261204-160000.wav", "project": "Proje", "voice": "Ahmet", "lang": "en",
          "model": "standart", "seconds": 3.0, "words": 2, "created": "2026-12-04 16:00"}]))

    assert engine.call("library.import", path=str(old)) == {"voices": 1, "texts": 1, "outputs": 2}
    assert engine.call("library.import", path=str(old)) == {"voices": 0, "texts": 0, "outputs": 0}  # again: no duplicates
    assert [v["name"] for v in engine.call("voices.list")] == ["Ahmet"]
    hist = {h["file"]: h for h in engine.call("history.list")}
    assert hist["proje_20261204-160000.wav"]["voice"] == "Ahmet" and hist["proje_20261204-160000.wav"]["text_path"]
    assert hist["kayitsiz_20261204-150000.wav"]["project"] == "kayitsiz" and 1.9 <= hist["kayitsiz_20261204-150000.wav"]["seconds"] <= 2.1
    assert engine.call("history.text", file="proje_20261204-160000.wav")["text"] == "Üretilen metin."
    assert engine.call("history.remove", file="proje_20261204-160000.wav") is True
    assert "proje_20261204-160000.wav" not in {h["file"] for h in engine.call("history.list")}
    with pytest.raises(RuntimeError, match="Folder not found."):
        engine.call("library.import", path=str(tmp_path / "yok"))


def test_models_status_shape(engine):
    st = engine.call("models.status")
    assert [m["kind"] for m in st] == ["standart", "turbo", "cokdilli"]
    assert all({"downloaded", "bytes_on_disk", "approx_bytes", "name", "files_total"} <= set(m) for m in st)


def test_generate_without_model_reports_clear_error(tmp_path):
    e = Engine(str(tmp_path / "veri"), env={"HF_HOME": str(tmp_path / "bos-hf")})
    try:
        assert all(not m["downloaded"] for m in e.call("models.status"))
        e.call("generate.start", text="Merhaba.", lang="en", model="standart")
        ev = e.wait_event({"generate.error", "generate.done"})
        assert ev["event"] == "generate.error" and ev["message"] == "The Standard (English) model is not downloaded yet. Download the model first." and ev["kind"] == "user"
        assert e.call("job.stop")["stopping"] is False     # job finished, engine idle
    finally:
        e.close()


# ---------------- needs a model (slow) ----------------
@SLOW
def test_generate_resume_and_stop(engine, tmp_path):
    job = dict(text="First line of the test.\n\nNot guilty.\n\n\nThird line here.", project="Test Projesi",
               voice="", lang="en", model="standart", seed=7, auto_merge=True)
    engine.call("generate.start", **job)
    logs = []
    done = engine.wait_event({"generate.done", "generate.error"}, lambda m: logs.append(m))
    assert done["event"] == "generate.done", done
    entry = done["entry"]
    assert entry["project"] == "Test Projesi" and entry["model"] == "standart" and entry["words"] == 10
    assert Path(entry["path"]).exists() and Path(entry["text_path"]).read_text(encoding="utf-8") == job["text"]
    assert 2.0 < entry["seconds"] < 15.0
    progress = [m for m in logs if m.get("event") == "generate.progress"]
    assert progress[-1]["done"] == progress[-1]["total"] == 3

    # second round: everything from the cache
    engine.call("generate.start", **job)
    lines = []
    engine.wait_event({"generate.done"}, lambda m: lines.append(m.get("line", "")))
    assert sum("from cache" in line for line in lines) == 3
    assert len(engine.call("history.list")) == 2

    # stopping: new text, stop after the first part
    engine.call("generate.start", **{**job, "text": "Stop test one.\n\nStop test two.\n\nStop test three."})

    def stop_after_first(m):
        if m.get("event") == "generate.progress" and m["done"] == 1:
            engine.call("job.stop")
    ev = engine.wait_event({"generate.stopped", "generate.done"}, stop_after_first)
    assert ev["event"] == "generate.stopped" and ev["done"] < ev["total"]
    assert len(engine.call("history.list")) == 2


def test_watermarker_imports():
    """chatterbox calls the perth watermark when it builds the model; without it you get a 'NoneType' error."""
    perth = pytest.importorskip("perth")     # installed only in the full runtime (requirements.txt)
    assert perth.PerthImplicitWatermarker is not None


@pytest.mark.skipif(os.environ.get("SES_TEST_MODEL") != "1", reason="needs the network (SES_TEST_MODEL=1)")
@pytest.mark.parametrize("parallel", [False, True])
def test_download_resumes_where_it_stopped(tmp_path, monkeypatch, parallel):
    """A stopped download keeps its chunk state, then resumes from that byte; with parallel chunks too."""
    import json
    import huggingface_hub.constants as hc
    from ses_engine import models
    monkeypatch.setattr(hc, "HF_HUB_CACHE", str(tmp_path))
    monkeypatch.setenv("SES_NO_XET", "1")   # xet cannot resume; this tests the resumable HTTPS path
    if parallel:   # split the 6 MB file into 1 MB chunks and download over 8 connections
        monkeypatch.setattr(models, "PIECE", 1 << 20)
        monkeypatch.setattr(models, "SINGLE_BELOW", 0)
    repo, name = "ResembleAI/chatterbox-turbo", "ve.safetensors"   # ~6 MB
    blobs = tmp_path / "models--ResembleAI--chatterbox-turbo" / "blobs"

    seen = []
    with pytest.raises(models.DownloadStopped):
        models._fetch(repo, name, seen.append, lambda: bool(seen) and seen[-1] >= 2_000_000)
    states = list(blobs.glob("*.ses.json"))
    assert len(list(blobs.glob("*.ses.part"))) == 1 and len(states) == 1
    stopped_at = sum(json.loads(states[0].read_text()).values())
    assert 2_000_000 <= stopped_at < 5_000_000

    resumed = []
    path = models._fetch(repo, name, resumed.append, lambda: False)   # raises if the sha256 does not match
    assert resumed[0] == stopped_at                 # from where it stopped, not from the start
    assert path.exists() and path.is_symlink()      # snapshots/<commit>/ve.safetensors -> blobs/<sha256>
    assert path.stat().st_size > 5_000_000
    assert not list(blobs.glob("*.ses.*"))


@pytest.mark.skipif(os.environ.get("SES_TEST_MODEL") != "1", reason="needs the network (SES_TEST_MODEL=1)")
def test_download_uses_xet_and_cleans_up_when_stopped(tmp_path, monkeypatch):
    """A large file downloads with xet (sha256 verified); if stopped, no half file is left behind."""
    import huggingface_hub.constants as hc
    from ses_engine import models
    monkeypatch.setattr(hc, "HF_HUB_CACHE", str(tmp_path))
    monkeypatch.setattr(models, "XET_MIN_REMAINING", 0)
    used = []
    real = models._fetch_xet
    monkeypatch.setattr(models, "_fetch_xet", lambda *a: (used.append(1), real(*a))[1])
    repo, name = "ResembleAI/chatterbox-turbo", "ve.safetensors"
    blobs = tmp_path / "models--ResembleAI--chatterbox-turbo" / "blobs"

    with pytest.raises(models.DownloadStopped):
        models._fetch(repo, name, lambda n: None, lambda: True)
    assert used and not list(blobs.glob("*.ses.*"))

    seen = []
    path = models._fetch(repo, name, seen.append, lambda: False)
    assert len(used) == 2 and seen[-1] == path.stat().st_size > 5_000_000
    assert path.is_symlink() and not list(blobs.glob("*.ses.*"))


def test_download_lock_refuses_second_process(tmp_path):
    from ses_engine import models
    lock = tmp_path / "x.lock"
    with models._Lock(lock):
        with pytest.raises(RuntimeError, match="another process"):
            with models._Lock(lock):
                pass
