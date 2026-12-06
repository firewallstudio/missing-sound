// The Python voice engine: one JSON object per line over stdin/stdout (docs/ENGINE.md).
// Calls are matched by id; events go to onEvent. If the process dies on its own it is
// started once more; a second death calls onFailure (same rule as the Mac app's EngineClient).
// `env` is read at every launch, so a restart starts in the language chosen meanwhile (SES_LANG).
const { spawn } = require('node:child_process')
const fs = require('node:fs')
const { L } = require('../renderer/format.js')

/// Splits a byte stream into lines; keeps the unfinished tail for the next chunk.
class LineBuffer {
  constructor() { this.tail = '' }
  push(text) {
    const parts = (this.tail + text).split('\n')
    this.tail = parts.pop()
    return parts.map(l => l.replace(/\r$/, '')).filter(l => l.trim())
  }
}

class EngineClient {
  constructor({ python, engineDir, env, logPath }) {
    this.python = python
    this.engineDir = engineDir
    this.env = env
    this.logPath = logPath
    this.onEvent = () => {}
    this.onFailure = () => {}
    this.onRestart = () => {}
    this.pending = new Map()
    this.nextId = 1
    this.restarts = 0
    this.stopping = false
    this.proc = null
  }

  /// Starts the process and resolves on its `ready` event.
  start() {
    return new Promise((resolve, reject) => {
      this.readyWaiter = { resolve, reject }
      try { this.launch() } catch (e) { reject(e) }
    })
  }

  launch() {
    const log = fs.openSync(this.logPath, 'a')
    const p = spawn(this.python, ['-m', 'ses_engine', 'serve'], {
      cwd: this.engineDir, env: this.env, stdio: ['pipe', 'pipe', log], windowsHide: true,
    })
    fs.closeSync(log)
    this.proc = p
    const lines = new LineBuffer()
    p.stdout.setEncoding('utf8')
    p.stdout.on('data', chunk => { for (const line of lines.push(chunk)) this.received(line) })
    p.on('error', err => this.terminated(p, err.message))
    p.on('exit', code => this.terminated(p, L(`exit code ${code}`, `çıkış kodu ${code}`)))
  }

  received(line) {
    let msg
    try { msg = JSON.parse(line) } catch { return }   // library noise on stdout
    if (msg.event === 'ready') {
      const w = this.readyWaiter
      this.readyWaiter = null
      if (w) w.resolve(msg)
      else this.onRestart()
      return
    }
    if (msg.event) return this.onEvent(msg.event, msg)
    const waiter = this.pending.get(msg.id)
    if (!waiter) return
    this.pending.delete(msg.id)
    if (msg.error) {
      const e = new Error(msg.error.message || L('Unknown error', 'Bilinmeyen hata'))
      e.kind = msg.error.kind || 'internal'
      waiter.reject(e)
    } else {
      waiter.resolve(msg.result)
    }
  }

  terminated(proc, why) {
    if (proc !== this.proc) return
    this.proc = null
    for (const w of this.pending.values()) w.reject(Object.assign(new Error(L('The voice engine stopped.', 'Ses motoru kapandı.')), { kind: 'internal' }))
    this.pending.clear()
    if (this.stopping) return
    if (this.readyWaiter) {   // died before it was ready
      const w = this.readyWaiter
      this.readyWaiter = null
      return w.reject(new Error(L(`The voice engine did not start (${why}).`, `Ses motoru başlamadı (${why}).`)))
    }
    if (this.restarts >= 1) {
      return this.onFailure(L(`The voice engine stopped twice (${why}). Details: ${this.logPath}`, `Ses motoru iki kez kapandı (${why}). Ayrıntılar: ${this.logPath}`))
    }
    this.restarts += 1
    this.onEvent('engine.exited', {})
    try { this.launch() } catch (e) { this.onFailure(L(`The voice engine could not restart: ${e.message}`, `Ses motoru yeniden başlatılamadı: ${e.message}`)) }
  }

  call(method, params = {}) {
    return new Promise((resolve, reject) => {
      if (!this.proc) return reject(Object.assign(new Error(L('The voice engine is not running.', 'Ses motoru çalışmıyor.')), { kind: 'internal' }))
      const id = this.nextId++
      this.pending.set(id, { resolve, reject })
      this.proc.stdin.write(JSON.stringify({ id, method, params }) + '\n', 'utf8')
    })
  }

  /// Asks the engine to stop, then kills it if it is still there.
  shutdown() {
    this.stopping = true
    const p = this.proc
    if (!p) return
    try { p.stdin.write(JSON.stringify({ id: 0, method: 'shutdown', params: {} }) + '\n') } catch {}
    setTimeout(() => { try { p.kill() } catch {} }, 3000).unref()
  }
}

module.exports = { EngineClient, LineBuffer }
