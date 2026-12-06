"""Usage:  python -m ses_engine serve"""
import os
import sys

# Keep huggingface_hub's own download off xet: models._fetch does the download and calls xet
# itself, with progress and stop checks (docs/ENGINE.md).
# Must be set before huggingface_hub is imported.
os.environ.setdefault("HF_HUB_DISABLE_XET", "1")


def main() -> int:
    cmd = sys.argv[1] if len(sys.argv) > 1 else "serve"
    if cmd == "serve":
        from .server import main as serve
        return serve()
    if cmd == "version":
        from pathlib import Path
        print((Path(__file__).resolve().parent.parent / "VERSION").read_text().strip())
        return 0
    from .i18n import t
    print(t("Usage: python -m ses_engine [serve|version]", "Kullanım: python -m ses_engine [serve|version]"),
          file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
