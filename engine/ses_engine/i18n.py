"""The language of every text the engine shows to the user: English ("en", default) or Turkish ("tr").

Read from SES_LANG at start; `language.set` changes it while running. Both texts stand at the
call site: t("Voice not found.", "Ses bulunamadı."). Data (JSON keys, status values, folder names,
model keys) is never translated.
"""
from __future__ import annotations

import os

LANGS = ("en", "tr")
DEFAULT = "en"


def _known(value) -> str:
    """The language code if it is one we speak, otherwise ""."""
    code = value.strip().lower() if isinstance(value, str) else ""
    return code if code in LANGS else ""


_lang = _known(os.environ.get("SES_LANG")) or DEFAULT


def lang() -> str:
    return _lang


def set_lang(value) -> str:
    """Switches the language for everything produced from now on. Raises ValueError for an unknown code."""
    global _lang
    code = _known(value)
    if not code:
        raise ValueError(value)
    _lang = code
    return _lang


def t(en, tr):
    """Picks the English or the Turkish value by the current language."""
    return tr if _lang == "tr" else en
