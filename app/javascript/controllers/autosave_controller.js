import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"
import { csrfToken } from "lib/request"
import { track, unsavedKey } from "lib/saves"

const FIRST_RETRY = 5000
const MAX_RETRY = 60000
// Browsers refuse keepalive requests with bodies over 64 KB.
const KEEPALIVE_LIMIT = 60000

// An always-open editor that saves itself: a verse's note, or a focus's scratchpad (param "scratchpad"). It saves a
// moment after typing stops, when focus leaves the editor, and when the verse changes (this controller disconnecting).
//
// While the editor is on screen, failed saves retry with backoff. Once it's gone it never
// retries: a newer editor for the same verse may have saved since. Instead, text that didn't
// save waits in sessionStorage and comes back the next time this verse's editor opens.
//
// It announces "<param>:text" as the text changes and "<param>:saved" after each save.
//
// A new note on the focus as a whole has nowhere to save until its first save makes it: the form posts, and the reply
// says where to save from then on (X-Save-Url, X-Save-Method), and where to start again if clearing it deletes it.
export default class extends Controller {
  static targets = ["editor", "status"]
  static values = { unitId: Number, focusId: Number, param: { type: String, default: "note" }, key: String, delay: { type: Number, default: 800 } }

  connect() {
    this.attempts = 0
    this.method ||= (this.element.querySelector("input[name=_method]")?.value || this.element.getAttribute("method") || "put").toUpperCase()
    this.retryNow = () => { if (this.retrying && document.visibilityState === "visible") this.save() }
    window.addEventListener("online", this.retryNow)
    document.addEventListener("visibilitychange", this.retryNow)
  }

  disconnect() {
    window.removeEventListener("online", this.retryNow)
    document.removeEventListener("visibilitychange", this.retryNow)
    this.disconnected = true
    this.save()
  }

  // Lexxy may normalize the stored HTML on load; remember that as "already saved".
  ready() {
    this.saved = this.editorTarget.value
    this.#announceText()

    const unsaved = this.#unsaved
    if (unsaved == null) return
    this.editorTarget.value = unsaved
    if (this.editorTarget.value === this.saved) {
      this.#unsaved = null
    } else {
      this.restored = true
      this.#announceText()
      this.save()
    }
  }

  changed() {
    this.#announceText()
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.save(), this.delayValue)
  }

  // The form is never submitted by hand; Enter must not leave the page.
  prevent(event) {
    event.preventDefault()
  }

  // Saves what hasn't been, and says (when every save under way is done) whether it all got there.
  async flush() {
    if (this.saved === undefined) return true // not loaded yet, so nothing written
    await this.save()
    return this.editorTarget.value === this.saved
  }

  save() {
    clearTimeout(this.timer)
    this.retrying = false
    if (this.inflight) { this.queued = true; return this.pending }

    const value = this.editorTarget.value
    if (value === this.saved) return

    this.pending = this.#send(value)
    return this.keyValue ? track(this.keyValue, this.pending) : this.pending
  }

  async #send(value) {
    this.inflight = true
    this.#status("Saving…")
    let failure = "Couldn't save; retrying…"
    let retry = true
    try {
      const body = JSON.stringify({ focus_id: this.focusIdValue, [this.paramValue]: { content: value } })
      const response = await fetch(this.element.action, {
        method: this.method,
        headers: {
          "Content-Type": "application/json",
          "Accept": "text/vnd.turbo-stream.html",
          "X-CSRF-Token": csrfToken()
        },
        body,
        keepalive: body.length < KEEPALIVE_LIMIT
      })
      // fetch follows redirects, so a save bounced to the sign-in page still looks ok; it saved nothing.
      // The session cookie is shared, so signing in from another tab lets the next retry through.
      if (response.redirected) {
        failure = "Not saved: you've been signed out. Sign in from another tab and it will save."
        throw new Error("redirected")
      }
      if (!response.ok) {
        // Server trouble may pass; any other refusal will only repeat.
        retry = response.status >= 500 || response.status === 408 || response.status === 429
        // A thread with no note doesn't last (see thread_controller), so one can go while its editor is open.
        this.gone = response.status === 404 && this.keyValue.startsWith("thread-")
        if (this.gone) failure = "Not saved: this thread has gone. Copy your words to keep them."
        else if (response.status === 409) failure = "Not saved: this focus is no longer current."
        else if (!retry) failure = this.paramValue === "note" ? "Couldn't save this note." : "Couldn't save."
        throw new Error(response.status)
      }

      this.saved = value
      this.attempts = 0
      this.#unsaved = null
      const saveTo = response.headers.get("X-Save-Url")
      if (saveTo) {
        this.element.action = saveTo
        this.method = response.headers.get("X-Save-Method") || "PUT"
      }
      const noted = response.headers.get("X-Noted") === "true"
      const noteId = response.headers.get("X-Note-Id")
      window.dispatchEvent(new CustomEvent(`${this.paramValue}:saved`, { detail: { unitId: this.unitIdValue, focusId: this.focusIdValue, noteId, noted, element: this.element } }))
      Turbo.renderStreamMessage(await response.text())
      this.#status(this.restored ? "Saved changes that hadn't saved before" : "Saved")
      this.restored = false
    } catch {
      this.#unsaved = value
      this.#status(failure)
      if (retry && !this.disconnected) {
        this.retrying = true
        this.timer = setTimeout(() => this.save(), Math.min(FIRST_RETRY * 2 ** this.attempts++, MAX_RETRY))
      }
    } finally {
      this.inflight = false
      if (this.queued) { this.queued = false; await this.save() }
    }
  }

  get #storageKey() {
    return unsavedKey(this.paramValue, this.keyValue || `${this.focusIdValue}:${this.unitIdValue}`)
  }

  // Storage can be unavailable (private windows, blocked site data); then there's nothing to restore.
  get #unsaved() {
    try { return sessionStorage.getItem(this.#storageKey) } catch { return null }
  }

  set #unsaved(value) {
    try {
      if (value == null) sessionStorage.removeItem(this.#storageKey)
      else sessionStorage.setItem(this.#storageKey, value)
    } catch {}
  }

  // The plain text, for the phone sheet's handle (sheet_controller.js, focus_sheet_controller.js).
  #announceText() {
    const text = new DOMParser().parseFromString(this.editorTarget.value, "text/html").body.textContent.replace(/\s+/g, " ").trim()
    window.dispatchEvent(new CustomEvent(`${this.paramValue}:text`, { detail: { text, element: this.element } }))
  }

  #status(text) {
    if (this.hasStatusTarget) this.statusTarget.textContent = text
  }
}
