"""Small engine client for tests and trying things by hand."""
import json
import os
import subprocess
import sys
from pathlib import Path

ENGINE_DIR = Path(__file__).resolve().parent.parent


class Engine:
    def __init__(self, data_dir: str, python: str = sys.executable, env: dict | None = None):
        e = {**os.environ, "SES_KLASOR": str(data_dir), **(env or {})}
        self.p = subprocess.Popen([python, "-m", "ses_engine", "serve"], cwd=str(ENGINE_DIR), env=e,
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                  text=True, encoding="utf-8", bufsize=1)
        self.n = 0
        self.events = []
        self.last_error = None      # the error object of the last failed call: {message, kind}
        self.ready = self._read()

    def _read(self) -> dict:
        line = self.p.stdout.readline()
        if not line:
            raise RuntimeError("The engine closed.")
        return json.loads(line)

    def call(self, method: str, **params):
        self.n += 1
        self.p.stdin.write(json.dumps({"id": self.n, "method": method, "params": params}) + "\n")
        self.p.stdin.flush()
        while True:
            msg = self._read()
            if msg.get("id") == self.n:
                if "error" in msg:
                    self.last_error = msg["error"]
                    raise RuntimeError(msg["error"]["message"])
                return msg["result"]
            self.events.append(msg)

    def wait_event(self, names, on_event=None) -> dict:
        while True:
            msg = self.events.pop(0) if self.events else self._read()
            if on_event:
                on_event(msg)
            if msg.get("event") in names:
                return msg

    def close(self):
        try:
            self.call("shutdown")
        except Exception:
            pass
        self.p.wait(timeout=30)
