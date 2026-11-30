import { Controller } from "@hotwired/stimulus"
import { focusAtEnd } from "lib/caret"
import { settled } from "lib/saves"

const TAB_KEY = "reader-sheet-tab"
const TW = `<svg class="tw" viewBox="0 0 15 12" aria-hidden="true"><path d="M1 9c2.5 0 2.5-6 5-6s2.5 6 5 6c1.6 0 2.4-2.2 3-4"/><circle cx="14" cy="3" r=".9" fill="currentColor" stroke="none"/></svg>`

// The reader's note sheet, turned between its tabs: the passage's note, a thread's note, and the focus. The tab stays
// put as the verse changes, and for the sitting (sessionStorage); f turns to the focus and back. The Thread tab is there
// only while thread_controller names a thread (the thread value): without one the passage's note shows in its place,
// until there's one again. It is that thread's note, the verses with notes of their own, and Close or Reopen (Discard, with no note). The focus tab lists the notes on the whole focus, newest
// first, under a "+ New note" slip (n): a note opens as an editor in its place, one at a time, and stays open until
// Esc or another is opened; a new one left empty goes. A new note is made, and handed its number, by its first save
// (the reply puts its number in its head). On phones the sheet's handle shows the tab it's on, and a change of verse
// turns the Thread tab back to the passage's note.
export default class extends Controller {
  static targets = ["tab", "pane", "slip", "notes", "row", "newRow", "head", "count", "unitPreview", "focusPreview", "back",
    "threadTab", "threadName", "threadPreview", "threadEditor", "threadOwn", "threadFoot"]
  static values = { next: Number, newUrl: String, thread: Object }

  connect() {
    this.focusText = ""
    const stored = this.#stored || "unit"
    // On phones a new page is a new passage, and the handle starts on its note.
    this.#show(stored === "thread" && this.#onPhone ? "unit" : stored)
  }

  get tab() { return ["thread", "focus"].find(tab => this.element.classList.contains(`on-${tab}`)) || "unit" }

  pick(event) { this.#show(event.currentTarget.dataset.tab) }

  // Turns to a tab, and remembers it as the one chosen.
  #show(tab) {
    this.chosen = this.#stored = tab
    this.#turn()
  }

  #turn() {
    const tab = this.chosen === "thread" && !this.threadValue.id ? "unit" : this.chosen
    this.element.classList.toggle("on-thread", tab === "thread")
    this.element.classList.toggle("on-focus", tab === "focus")
    this.tabTargets.forEach(t => t.setAttribute("aria-selected", t.dataset.tab === tab))
    this.paneTargets.forEach(p => p.hidden = p.dataset.tab !== tab)
    this.#preview()
  }

  // ---------- the thread's note ----------

  threadValueChanged(thread) {
    this.threadTabTarget.hidden = !thread.id
    this.#loadThreadEditor(thread)
    if (thread.id) {
      const name = `Thread · ${thread.label}${thread.open ? "" : " (closed)"}`
      this.threadTabTarget.innerHTML = `${TW}<span class="tab-label"></span>`
      this.threadTabTarget.lastChild.textContent = this.threadNameTarget.textContent = name
      this.threadPreviewTarget.textContent = thread.note || "No note yet"
      this.threadPreviewTarget.classList.toggle("empty", !thread.note)
      this.#fillOwn(thread.own)
      this.#fillFoot(thread)
    }
    if (this.chosen) this.#turn()
  }

  // One editor, for the thread named: swapped only for another thread, so it isn't reloaded as you read. The old one
  // saves itself as it goes, and a thread come back to loads once its save is in.
  async #loadThreadEditor({ id, url }) {
    const frame = this.threadEditorTarget.querySelector("turbo-frame")
    if (frame && frame.dataset.thread === String(id)) return
    frame?.remove()
    if (!id) return
    const fresh = document.createElement("turbo-frame")
    fresh.id = "thread_note_editor"
    fresh.dataset.thread = id
    this.threadEditorTarget.append(fresh)
    await new Promise(done => setTimeout(done)) // an editor just removed starts its save as it disconnects
    await settled(`thread-${id}`)
    if (fresh.isConnected) fresh.src = url
  }

  #fillOwn(labels) {
    this.threadOwnTarget.hidden = !labels.length
    this.threadOwnTarget.textContent = labels.length === 1
      ? `${labels[0]} has a note of its own, kept apart from this one.`
      : `${labels.join(", ")} have notes of their own, kept apart from this one.`
  }

  // Redrawn only when it changes, so a button keeps the keyboard's place.
  #fillFoot({ id, open, note }) {
    const noted = Boolean(note)
    const key = `${id}:${open}:${noted}`
    if (this.threadFootTarget.dataset.thread === key) return
    this.threadFootTarget.dataset.thread = key
    const focused = this.threadFootTarget.contains(document.activeElement)
    const [action, verb, why] = open
      ? noted ? ["close", "Close the thread", "When it's all there. Reopen it any time to add more."]
        : ["close", "Discard the thread", "A thread is kept only with a note."]
      : noted ? ["reopen", "Reopen", "Closed. Its note can still be written; reopen it to add or take out verses."]
        : ["discard", "Discard the thread", "With no note, it will be dropped. Write one to keep it."]
    this.threadFootTarget.innerHTML = `<button type="button" data-action="thread#${action}" data-id="${Number(id)}">${verb}</button><span>${why}</span>`
    if (focused) this.threadFootTarget.querySelector("button").focus()
  }

  // ⇧T, or the pill's label.
  openThread() {
    this.#show("thread")
    this.#openOnPhone()
  }

  // On phones the handle follows what you're reading: a new verse turns the Thread tab back to the passage's note.
  moved() {
    if (this.chosen === "thread" && this.#onPhone) this.#show("unit")
  }

  get #onPhone() { return Boolean(this.element.querySelector(".panel-handle").offsetParent) }

  key(event) {
    if (event.target.closest("input, textarea, [contenteditable]") || event.metaKey || event.ctrlKey || event.altKey) return
    if (event.key === "f") { event.preventDefault(); this.#show(this.tab === "focus" ? "unit" : "focus") }
    else if (event.key === "n" && this.tab === "focus") { event.preventDefault(); this.newNote() }
  }

  // Esc while writing a note on the focus puts it away (before the phone's sheet would close). On the passage's note
  // under another focus, it goes back to the current focus's.
  escape(event) {
    if (this.tab === "unit" && this.hasBackTarget) {
      event.stopImmediatePropagation()
      const writing = !!event.target.closest?.("#note_editor [contenteditable]")
      this.backTarget.click()
      if (writing) this.#focusEditor()
      return
    }
    const row = this.openRow
    if (!row?.contains(event.target)) return
    event.stopImmediatePropagation()
    const fresh = row.classList.contains("fs-unsaved")
    this.#close()
    ;(row.isConnected && !fresh ? row.querySelector(".fs-open") : this.slipTarget).focus()
  }

  // ---------- the passage's note under another focus ----------

  // Chosen from the list under the focus (focus:chose): its note is on its way into the editor's frame.
  chose() {
    this.#show("unit")
    this.#openOnPhone()
    this.#focusEditor()
  }

  // Once the passage's editor has loaded, the caret at the end of it.
  #focusEditor() {
    const frame = document.getElementById("note_editor")
    frame?.addEventListener("turbo:frame-load", () => setTimeout(() => {
      const editor = frame.querySelector("lexxy-editor [contenteditable]")
      if (editor) focusAtEnd(editor)
    }), { once: true })
  }

  #openOnPhone() {
    const handle = this.element.querySelector(".panel-handle")
    if (handle.offsetParent && !this.element.classList.contains("open")) handle.click()
  }

  // ---------- the notes on the whole focus ----------

  // A new note in the slip's place, headed with the number it will likely be given.
  newNote() {
    this.#openOnPhone()
    const row = this.newRowTarget.content.firstElementChild.cloneNode(true)
    row.querySelector(".fs-num").textContent = `Focus ${this.nextValue}`
    this.notesTarget.prepend(row)
    this.#open(row)
  }

  open(event) { this.#open(event.currentTarget.closest(".fs-note")) }

  // Its editor, in its place, with the caret at the end; the one open before is put away.
  #open(row) {
    if (row === this.openRow) return
    this.#close()
    this.openRow = row
    this.focusText = ""
    row.classList.add("open")
    this.slipTarget.hidden = row.classList.contains("fs-unsaved")
    const frame = document.createElement("turbo-frame")
    frame.id = "focus_note_editor"
    frame.row = row // its last save comes as it's put away, out of the row
    frame.src = row.dataset.editorUrl
    frame.addEventListener("turbo:frame-load", () => setTimeout(() => {
      const editor = row.querySelector("lexxy-editor [contenteditable]")
      if (editor && this.openRow === row) focusAtEnd(editor)
      row.scrollIntoView({ block: "nearest" })
    }), { once: true })
    row.querySelector(".fs-editor").append(frame)
    this.#preview()
  }

  // Its editor goes, saving as it disconnects; its text stays in the row (the save's reply confirms it). A new note
  // left empty goes with it, as does one cleared.
  #close() {
    const row = this.openRow
    if (!row) return
    this.openRow = null
    const text = row.querySelector(".lexxy-editor__content")?.innerText.trim() ?? ""
    row.querySelector("turbo-frame")?.remove()
    row.classList.remove("open")
    if (text) row.querySelector(".fs-text").textContent = text
    else if (row.classList.contains("fs-unsaved")) row.remove()
    this.slipTarget.hidden = false
    this.#count()
  }

  // Leaving a new note while it's still empty puts the slip back.
  left(event) {
    const row = this.openRow
    if (!row?.classList.contains("fs-unsaved") || !row.contains(event.target) || row.contains(event.relatedTarget)) return
    setTimeout(() => {
      const empty = !row.querySelector(".lexxy-editor__content")?.textContent.trim()
      if (this.openRow === row && !row.contains(document.activeElement) && empty) this.#close()
    }, 150)
  }

  // A note on the whole focus saved (note:saved). A new one now has an id (a new one, if it was cleared and written
  // again): its editor reopens from where it saves, and the reply finds its head and text by it. Cleared, it's gone,
  // and writing again makes another; put away cleared, its row goes too.
  saved({ detail: { noteId, noted, element } }) {
    const row = element?.closest?.("turbo-frame#focus_note_editor")?.row
    if (!row?.isConnected) return
    if (noted && row.dataset.noteId !== noteId) {
      row.classList.remove("fs-unsaved")
      row.dataset.noteId = noteId
      row.dataset.editorUrl = element.action
      row.id = `focus_sheet_note_${noteId}`
      row.querySelector(".fs-meta").id = "new_focus_note_head"
      row.querySelector(".fs-text").id = `focus_sheet_text_note_${noteId}`
    } else if (!noted) {
      row.classList.add("fs-unsaved")
      delete row.dataset.noteId
      row.dataset.editorUrl = this.newUrlValue
      if (row !== this.openRow) row.remove()
    }
    this.#count()
  }

  // A head with its own number in it: the next new note will get a later one.
  headTargetConnected(head) {
    if (head.dataset.number) this.nextValue = Math.max(this.nextValue, Number(head.dataset.number) + 1)
  }

  #count() {
    const count = this.rowTargets.filter(row => !row.classList.contains("fs-unsaved")).length
    this.countTarget.textContent = count ? `(${count})` : ""
    this.#preview()
  }

  // ---------- the phone's handle ----------

  // The editors report their text as it loads and changes (note:text): the passage's, or the open note on the focus.
  // (The thread's comes round through thread_controller, in the thread value.)
  text({ detail: { text, element } }) {
    if (element?.closest("#sheet_pane_thread")) return
    if (element?.closest(".fs-note")) {
      this.focusText = text
      this.#preview()
    } else {
      this.unitPreviewTarget.textContent = text || "Write a note"
      this.unitPreviewTarget.classList.toggle("empty", !text)
    }
  }

  // On the focus tab: the open note's first line, or how many there are.
  #preview() {
    const count = this.rowTargets.filter(row => !row.classList.contains("fs-unsaved")).length
    const text = this.openRow ? this.focusText : ""
    this.focusPreviewTarget.textContent = text ||
      (count ? `${count} ${count === 1 ? "note" : "notes"} on the whole focus` : "No notes on the focus yet")
    this.focusPreviewTarget.classList.toggle("empty", !text)
  }

  // Storage can be unavailable (private windows, blocked site data); then the sheet opens on the passage's note.
  get #stored() {
    try { return sessionStorage.getItem(TAB_KEY) } catch { return null }
  }

  set #stored(tab) {
    try { sessionStorage.setItem(TAB_KEY, tab) } catch {}
  }
}
