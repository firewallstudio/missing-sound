"""Kullanım:  python -m ses_engine serve"""
import sys


def main() -> int:
    cmd = sys.argv[1] if len(sys.argv) > 1 else "serve"
    if cmd == "serve":
        from .server import main as serve
        return serve()
    if cmd == "version":
        from pathlib import Path
        print((Path(__file__).resolve().parent.parent / "VERSION").read_text().strip())
        return 0
    print("Kullanım: python -m ses_engine [serve|version]", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
