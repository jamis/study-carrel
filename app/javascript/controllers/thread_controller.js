import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"
import { csrfToken } from "lib/request"
import { hasUnsaved, settled } from "lib/saves"

// A thread gathers verses that make one point, with a note on them together (see docs/plans/threads.md). This puts it
// in the reader, beside lectio: the pill in the steps row (start one, add or take out the verse you're on, close,
// reopen), the thread previewed over the focus while you're on a verse outside it, and, on one of its verses, the
// thread read together in the passage's place with the verse you're on set apart. It also tells the note sheet which
// thread its Thread tab is for (focus_sheet_controller draws it). The server's answers are the truth:
// each change is sent, and the thread it answers with is what's drawn. The page starts from the JSON embedded in it
// (this chapter's threads, and the open one from wherever it is), which this keeps current as it goes.
//
// A thread lasts only with a note: without one, closing it discards it, and a page left open lets go of it once it
// has gone untouched as long as the server keeps it.
//
// Lectio still draws the verse you're on (clauses, search marks and all): its body is moved into that verse's place in
// the thread and back, so clause mode applies to that verse alone.
const TW = `<svg class="tw" viewBox="0 0 15 12" aria-hidden="true"><path d="M1 9c2.5 0 2.5-6 5-6s2.5 6 5 6c1.6 0 2.4-2.2 3-4"/><circle cx="14" cy="3" r=".9" fill="currentColor" stroke="none"/></svg>`
const SHOWN_IN_PREVIEW = 4

const text = (value) => {
  const span = document.createElement("span")
  span.textContent = value
  return span.innerHTML.replaceAll('"', "&quot;")
}

export default class extends Controller {
  static targets = ["preview", "mark", "agg", "slot"]
  static values = { url: String, lasts: Number }

  connect() {
    // Held on to: by the time this controller goes, the next page's may be in the document.
    this.script = document.querySelector("script[data-threads]")
    const data = JSON.parse(this.script?.textContent || "{}")
    // What the page knows of this focus's threads: this chapter's, and the open one even from another chapter.
    this.threads = [...(data.threads || [])]
    if (data.open && !this.threads.some(t => t.id === data.open.id)) this.threads.push(data.open)
    this.threads.forEach(t => this.timed(t))

    this.verses = new Map()
    this.unitIds = new Map()
    this.element.querySelectorAll("[data-lectio-target=unit]").forEach(u => {
      const number = Number(u.dataset.number)
      this.verses.set(Number(u.dataset.unitId), { number, label: u.dataset.label, body: u.textContent.trim() })
      this.unitIds.set(number, Number(u.dataset.unitId))
    })
    this.current = Number(this.element.dataset.lectioCurrentValue)
    this.now = this.element.querySelector(".now")
    this.body = this.element.querySelector("[data-lectio-target=body]")
    this.choosing = false
    this.busy = false
    this.which = 0 // of the closed threads holding the verse you're on, newest first
    this.panel = this.element.querySelector(".panel")
    // The verses above the one you're on change height with the window; the focus follows.
    this.observer = new ResizeObserver(() => this.place())
    this.observer.observe(this.aggTarget)
    this.dropStale() // a page back from Turbo's cache may be an old one
    this.render()
  }

  disconnect() {
    this.observer?.disconnect()
    this.reset()
  }

  // ---------- what's what ----------

  get uid() { return this.unitIds.get(this.current) }
  get open() { return this.threads.find(t => t.open) }
  // In this chapter (the reader has all its verses on the page).
  local(thread) { return thread.verses.length > 0 && this.verses.has(thread.verses[0].id) }
  holds(thread, uid) { return thread.verses.some(v => v.id === uid) }
  get closed() {
    return this.threads.filter(t => !t.open && this.local(t)).sort((a, b) => (Date.parse(b.closed_at) || 0) - (Date.parse(a.closed_at) || 0))
  }

  get holding() { return this.closed.filter(t => this.holds(t, this.uid)) }

  // The thread to read together here: the open one if it holds the verse, else a closed one that does.
  get shown() {
    const open = this.open
    if (open && this.holds(open, this.uid)) return open
    const holding = this.holding
    return holding[this.which % holding.length]
  }

  // The sheet's Thread tab is for the open thread, wherever you are; with none open, for the closed one read here.
  get tabbed() { return this.open || this.shown }

  // ---------- going stale ----------

  // When it would go without a note, by this device's clock: the server says how long it has left, not when.
  timed(thread) {
    thread.expires ??= Date.now() + thread.lasts_ms
    return thread
  }

  stale(thread) { return !thread.note && Date.now() > thread.expires }

  dropStale() {
    const before = this.threads.length
    this.threads = this.threads.filter(t => !this.stale(t))
    return this.threads.length < before
  }

  // Coming back to the page.
  expire() {
    if (!this.busy && this.dropStale()) this.render()
  }

  // What the open thread's closing, as another is opened, comes to.
  fate(thread) { return thread.note ? `closes ${thread.verses_label}` : `discards ${thread.verses_label}, which has no note` }

  // ---------- drawing ----------

  render() {
    const open = this.open, shown = this.shown
    this.renderMark(open, shown)
    this.renderPreview(open)
    this.renderTogether(shown)
    this.renderSlot(open, shown)
    this.renderTab()
  }

  renderTab() {
    const t = this.tabbed
    const state = t ? { id: t.id, label: t.verses_label, open: t.open, note: t.note, url: `${this.urlValue}/${t.id}/note`, own: t.verses.filter(v => v.noted).map(v => v.label) } : {}
    this.panel.setAttribute("data-focus-sheet-thread-value", JSON.stringify(state))
  }

  // By the reference: that the verse is in the open thread, or in a closed one (offering to reopen it while another is open).
  renderMark(open, shown) {
    if (!shown) return this.markTarget.replaceChildren()
    const here = shown === open
    const together = shown.verses.length > 1
    const words = here ? (together ? `in the thread · ${shown.verses_label}` : "the thread starts here") : `a thread · ${shown.verses_label}`
    const holding = here ? [] : this.holding
    const many = holding.length > 1
      ? `<button type="button" class="head-btn" data-action="thread#another" title="This verse is in ${holding.length} threads">${holding.indexOf(shown) + 1} of ${holding.length} ›</button>` : ""
    const switching = this.markTarget.querySelector("[data-action='thread#another']") === document.activeElement
    this.markTarget.innerHTML = `<span class="in-thread${here ? "" : " was"}">${TW} ${text(words)}</span>` + many +
      (!here && open ? `<button type="button" class="head-btn" data-action="thread#reopen" data-id="${shown.id}" title="Reopening it ${text(this.fate(open))}">Reopen</button>` : "")
    if (switching) this.markTarget.querySelector("[data-action='thread#another']")?.focus()
  }

  // Over the focus, while the open thread doesn't hold the verse you're on: a line a verse, four at most.
  renderPreview(open) {
    const preview = this.previewTarget
    if (!open || this.holds(open, this.uid)) { preview.hidden = true; return preview.replaceChildren() }

    const vs = open.verses
    const shown = vs.length > SHOWN_IN_PREVIEW ? [vs[0], vs[1], null, vs[vs.length - 1]] : vs
    const where = this.local(open) ? `${text(open.verses_label)} <span>· not on this verse</span>` : `${text(open.reference)} <span>· in another chapter</span>`
    let html = `<div class="tp-head">${TW} Thread · ${where}</div>`
    shown.forEach((v, i) => {
      if (!v) return void (html += `<div class="tp-more">⋯ ${vs.length - 3} more</div>`)
      const before = shown[i - 1]
      if (before && v.number !== before.number + 1) html += `<div class="tp-gap">⋯</div>`
      const body = this.verses.get(v.id)?.body ?? v.text
      const target = this.local(open) ? `data-number="${v.number}" data-action="thread#goto"` : `data-href="${text(v.path || "")}" data-action="thread#visit"`
      html += `<button type="button" class="tp-line" ${target}><b>${text(v.label)}</b><span>${text(body)}</span></button>`
    })
    preview.innerHTML = html
    preview.hidden = false
  }

  // On a verse of a thread of two or more, the thread in the passage's place: the verse you're on is lectio's own body
  // (set apart), the others plain text run together in flows (see PassageThread#flows), each a way to itself; what's
  // left out between runs is marked.
  renderTogether(shown) {
    const agg = this.aggTarget
    const together = shown && shown.verses.length > 1 && this.local(shown)
    this.now.classList.toggle("together", Boolean(together))
    this.element.querySelector(".reader-col")?.style.removeProperty("--above")
    if (!together) {
      if (this.body.parentNode !== this.now) this.now.insertBefore(this.body, agg)
      agg.hidden = true
      return agg.replaceChildren()
    }

    const nodes = []
    let flow = null // the paragraph the verses you're not on are running into
    shown.verses.forEach((v, i) => {
      const before = shown.verses[i - 1]
      if (before && v.number !== before.number + 1) nodes.push(this.gap(before.number + 1, v.number - 1))
      const current = v.id === this.uid
      const row = document.createElement(current ? "div" : "span")
      row.className = "tv2"
      const number = document.createElement("span")
      number.className = "vn"
      number.textContent = v.label
      row.append(number)
      if (current) {
        row.classList.add("cur")
        row.append(this.body)
        nodes.push(row)
        flow = null
        return
      }
      row.dataset.number = v.number
      row.dataset.action = "click->thread#goto"
      row.append(this.verses.get(v.id)?.body ?? v.text)
      if (flow && v.joins) {
        flow.append(" ", row)
      } else {
        flow = document.createElement("div")
        flow.className = "tflow"
        flow.append(row)
        nodes.push(flow)
      }
    })
    agg.replaceChildren(...nodes)
    agg.hidden = false

    this.place()
  }

  // The focus makes room for the verses above the one you're on, so it keeps its line.
  place() {
    const agg = this.aggTarget, cur = agg.querySelector(".cur"), col = this.element.querySelector(".reader-col")
    if (!col) return
    if (agg.hidden || !cur) return col.style.removeProperty("--above")
    col.style.setProperty("--above", `${Math.round(cur.getBoundingClientRect().top - agg.getBoundingClientRect().top)}px`)
  }

  gap(from, to) {
    const label = (n) => this.verses.get(this.unitIds.get(n))?.label ?? n
    const div = document.createElement("div")
    div.className = "gap2"
    div.textContent = `⋯ ${from === to ? label(from) : `${label(from)}–${label(to)}`} left out`
    return div
  }

  // At the end of the steps: no thread, the Thread button; an open one, its pill (with the verse you're on to add or
  // take out when the thread is in this chapter); a closed one's verse, a dashed pill to reopen it.
  renderSlot(open, shown) {
    const label = this.verses.get(this.uid)?.label
    const name = (t) => `<button type="button" class="thread-label" data-action="thread#openTab" title="The thread's note (⇧T)">${TW}<span>${text(t.verses_label)}</span></button>`
    let html = ""
    if (open) {
      const here = this.holds(open, this.uid)
      html = `<span class="thread-pill">${name(open)}` +
        (this.local(open) ? `<button type="button" class="thread-tog${here ? " in" : ""}" data-action="thread#toggle" title="${here ? `Take ${text(label)} out of the thread` : `Add ${text(label)} to the thread`} (t)">${here ? "✓" : "+"} ${text(label)}</button>` : "") +
        `${this.shut(open)}</span>`
    } else if (shown) {
      html = `<span class="thread-pill closed">${name(shown)}` +
        `<button type="button" class="thread-reopen" data-action="thread#reopen" data-id="${shown.id}" title="Reopen it to add or take out verses (t)">Reopen</button></span>`
    } else {
      html = `<button type="button" class="step thread-start" data-action="thread#toggle" title="Start a thread with ${text(label)}, or add it to one you've closed (t)">${TW} Thread</button>`
    }
    if (this.choosing && !open && !shown) html += this.offer(label)
    this.slotTarget.innerHTML = html
  }

  // The open pill's last button. With no note it says (on phones, shows) that the thread goes.
  shut(thread) {
    return thread.note
      ? `<button type="button" class="thread-shut" data-action="thread#close" title="Close the thread: it's all there (c)">Close</button>`
      : `<button type="button" class="thread-shut discard" data-action="thread#close" title="Discard the thread: it has no note (c)" aria-label="Discard the thread"><span class="wide">Discard</span><span class="narrow" aria-hidden="true">✕</span></button>`
  }

  // A verse no thread holds, with threads closed in this chapter: add it to one of them (it reopens) or start a new one.
  offer(label) {
    const picks = this.closed.slice(0, 3).map(t => {
      const first = t.note || this.verses.get(t.verses[0].id)?.body || ""
      return `<button type="button" class="pick" data-action="thread#reopen" data-id="${t.id}" data-add="true">${TW} Reopen ${text(t.verses_label)} and add ${text(label)}<i>${text(first.length > 60 ? `${first.slice(0, 60).replace(/\s+\S*$/, "")}…` : first)}</i></button>`
    }).join("")
    return `<div class="thread-offer"><p>Add ${text(label)} to a thread you've closed? It reopens.</p>${picks}` +
      `<footer><button type="button" class="quiet" data-action="thread#cancel">Cancel</button><button type="button" class="btn" data-action="thread#start">New thread with ${text(label)}</button></footer></div>`
  }

  // Back to what the server rendered, for Turbo's cache and on the way out.
  reset() {
    if (!this.now) return
    if (this.body.parentNode !== this.now) this.now.insertBefore(this.body, this.aggTarget)
    this.now.classList.remove("together")
    this.aggTarget.hidden = true
    this.aggTarget.replaceChildren()
    this.previewTarget.hidden = true
    this.previewTarget.replaceChildren()
    this.markTarget.replaceChildren()
    this.slotTarget.replaceChildren()
    this.panel.setAttribute("data-focus-sheet-thread-value", "{}") // its editor goes, saving, and comes back fresh
    this.element.querySelector(".reader-col")?.style.removeProperty("--above")
    this.persist()
  }

  // The page's copy of the threads follows the changes, so Turbo's cached snapshot (the way back) isn't stale.
  persist() {
    if (this.script) this.script.textContent = JSON.stringify({ threads: this.threads.filter(t => this.local(t)), open: this.open ?? null })
  }

  // ---------- going to a verse ----------

  moved({ detail: { number } }) {
    if (number !== this.current) {
      this.which = 0
      this.dispatch("moved", { target: window })
    }
    this.current = number
    this.choosing = false
    this.render()
  }

  // "1 of 2 ›": the next of the closed threads holding this verse.
  another() {
    this.moving(() => {
      this.which = (this.which + 1) % this.holding.length
      this.render()
    })
  }

  // ⇧T, or the pill's label: the sheet, turned to the thread's note.
  openTab() {
    if (this.tabbed) this.dispatch("open", { target: window })
  }

  // ---------- what the sheet's editors report ----------

  // The thread's note as it reads now, for the handle and the offer of threads to reopen.
  noteText({ detail: { text, element } }) {
    const thread = this.threads.find(t => element.dataset.autosaveKeyValue === `thread-${t.id}`)
    const note = text || null
    if (!thread || note === thread.note) return // an editor loading says what's there already: no change
    const had = Boolean(thread.note)
    thread.note = note
    thread.expires = Date.now() + this.lastsValue
    if (had === Boolean(thread.note)) this.renderTab()
    else this.render() // Close or Discard
  }

  // A verse's own note saved or cleared under this focus.
  noteSaved({ detail: { unitId, focusId, noted, element } }) {
    // A thread's own, perhaps landing from the last page, after this one's threads were read.
    const thread = this.threads.find(t => element.dataset.autosaveKeyValue === `thread-${t.id}`)
    if (thread) {
      if (noted === Boolean(thread.note)) return
      thread.note = noted ? "…" : null
      thread.expires = Date.now() + this.lastsValue
      return this.render()
    }
    if (focusId !== Number(this.element.dataset.lectioFocusIdValue)) return
    const verses = this.threads.flatMap(t => t.verses).filter(v => v.id === unitId)
    if (!verses.length) return
    verses.forEach(v => v.noted = noted)
    this.renderTab()
  }

  goto(event) {
    if (String(window.getSelection())) return // the end of selecting some text, not a choice
    const number = Number(event.currentTarget.dataset.number)
    this.moving(() => this.application.getControllerForElementAndIdentifier(this.element, "lectio").select(number))
  }

  visit(event) {
    const href = event.currentTarget.dataset.href
    if (href) Turbo.visit(href)
  }

  // ---------- changing a thread ----------

  // t: add the verse you're on to the open thread, or take it out; with none open, start one, reopen the closed one
  // that holds it, or offer the closed ones.
  async toggle() {
    const open = this.open
    const uid = this.uid
    if (open) {
      if (!this.local(open)) return
      return this.holds(open, uid) ? this.send("DELETE", `${open.id}/units/${uid}`, { removed: open }) : this.send("POST", `${open.id}/units`, { unit_id: uid })
    }
    const closed = this.closed.find(t => this.holds(t, uid))
    if (closed) return this.send("PATCH", `${closed.id}/reopen`)
    if (this.closed.length) {
      this.choosing = true
      return this.render()
    }
    return this.start()
  }

  start() {
    this.choosing = false
    return this.send("POST", "", { unit_id: this.uid })
  }

  // c, or the pill's last button: with a note, it keeps its verses and its note; without one, it's discarded.
  close() {
    const open = this.open
    if (open) return this.send("PATCH", `${open.id}/close`, { removed: open })
  }

  // The tab's Discard, for a closed thread whose note has been cleared.
  discard(event) {
    const thread = this.threads.find(t => t.id === Number(event.currentTarget.dataset.id))
    if (thread) return this.send("PATCH", `${thread.id}/close`, { removed: thread })
  }

  // Reopening closes the open thread; from the offer it takes the verse you're on in with it.
  reopen(event) {
    const { id, add } = event.currentTarget.dataset
    this.choosing = false
    return this.send("PATCH", `${id}/reopen`, add ? { unit_id: this.uid } : undefined)
  }

  cancel() {
    this.choosing = false
    this.render()
  }

  away(event) {
    if (this.choosing && !event.target.closest(".thread-offer, .thread-start")) this.cancel()
  }

  key(event) {
    if (event.target.closest("input, textarea, [contenteditable]") || event.metaKey || event.ctrlKey || event.altKey) return
    if (event.target.closest("select") || event.isComposing) return
    if (event.key === "Escape" && this.choosing) return this.cancel()
    if (event.repeat) return
    if (event.key === "T") { event.preventDefault(); this.openTab() }
    else if (event.key === "t") { event.preventDefault(); this.toggle() }
    else if (event.key === "c") { event.preventDefault(); this.close() }
  }

  // Sends a change; what comes back is the thread as it now stands (none, if taking out its last verse ended it).
  async send(method, path, body = undefined) {
    if (this.busy) return // one change at a time: the next is decided from what this one answers
    this.busy = true
    // A thread's note still on its way goes first: the change may swap its editor out, or (taking out the last verse)
    // depends on whether there's a note at all. So the editor takes no typing until the change is made. Not saved,
    // nothing changes, and the thread's tab is shown, saying so.
    const composer = this.panel.querySelector("#sheet_pane_thread .composer")
    composer.inert = true
    try {
      // The open thread may be closed or discarded by this change, as may the one it names.
      if (await this.notesSaved([this.open, body?.removed]) && await this.saveNote()) await this.sendNow(method, path, body)
      else this.openTab()
    } finally {
      composer.inert = false
      this.busy = false
    }
  }

  // A note may be on its way from an editor already gone (the last page's), or waiting, unsaved, for an editor that
  // hasn't loaded yet. Neither thread may be discarded for want of it: the first is waited for, the second holds the
  // change up until its editor has it.
  async notesSaved(threads) {
    for (const thread of threads.filter(Boolean)) {
      const key = `thread-${thread.id}`
      await settled(key)
      if (hasUnsaved("note", key) && this.editor?.element.dataset.autosaveKeyValue !== key) return false
    }
    return true
  }

  // The Thread tab's editor, once it has loaded.
  get editor() {
    const form = this.panel.querySelector("#sheet_pane_thread form")
    const autosave = form && this.application.getControllerForElementAndIdentifier(form, "autosave")
    return autosave?.saved === undefined ? null : autosave
  }

  // One whose thread has gone has nowhere to save: having said so, it doesn't hold up letting go of it.
  async saveNote() {
    const editor = this.editor
    return !editor || editor.gone || editor.flush()
  }

  async sendNow(method, path, body) {
    const { removed, ...payload } = body ?? {}
    const headers = { "X-CSRF-Token": csrfToken(), Accept: "application/json" }
    if (body) headers["Content-Type"] = "application/json"
    const id = Number.parseInt(path) // none when starting one
    let response
    try {
      response = await fetch(path ? `${this.urlValue}/${path}` : this.urlValue, { method, headers, body: body ? JSON.stringify(payload) : undefined })
    } catch { return }
    // Gone (swept, or discarded from another page): let go of it.
    if (response.status === 404 && id) this.threads = this.threads.filter(t => t.id !== id)
    if (!response.ok) return this.render() // refused: what's drawn is as the server last said
    const { thread } = await response.json()
    if (thread) this.timed(thread)
    this.moving(() => {
      if (thread?.open) this.closeOthers(thread)
      if (thread) this.threads = this.threads.some(t => t.id === thread.id) ? this.threads.map(t => t.id === thread.id ? thread : t) : [...this.threads, thread]
      else if (removed) this.threads = this.threads.filter(t => t.id !== removed.id)
      this.choosing = false
      this.which = 0
      this.render()
    })
  }

  // Another thread is open now: the one that was is closed, or, with no note, gone.
  closeOthers({ id }) {
    this.threads = this.threads.filter(t => !t.open || t.id === id || t.note)
    this.threads.forEach(t => { if (t.open && t.id !== id) { t.open = false; t.closed_at = new Date().toISOString() } })
  }

  // Adding or taking out the verse you're on moves the thread between the top and the passage: animated where the
  // browser can, otherwise it just changes.
  moving(change) {
    if (document.startViewTransition && !matchMedia("(prefers-reduced-motion: reduce)").matches) {
      document.documentElement.classList.add("thread-moving")
      document.startViewTransition(change).finished.finally(() => document.documentElement.classList.remove("thread-moving"))
    } else change()
  }
}
