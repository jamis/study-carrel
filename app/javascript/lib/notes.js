// What the reread's controllers share about a note's row.

// A note's reference: its passage's ("Isaiah 40:6"), or its number on the focus ("focus 2"). A note on the whole
// focus written since the page loaded has only the number its reply put in its row.
export function citeOf(row) {
  if (!row) return ""
  if (row.dataset.cite) return row.dataset.cite
  const cite = row.querySelector(".rr-cite")?.textContent.trim() || ""
  return row.classList.contains("rr-free") ? cite.charAt(0).toLowerCase() + cite.slice(1) : cite
}

// A reference's book and the rest of it: "Isaiah 40:6" is "Isaiah" and "40:6"; a thread's "Isaiah 40:3–4, 6" is "Isaiah"
// and "40:3–4, 6". The rest is the run of words with a digit in them at its end.
function splitCite(text) {
  const match = text.match(/^(?:(.*?) )?(\S*\d\S*(?: \S*\d\S*)*)$/)
  return match ? [ match[1] || "", match[2] ] : [ "", text ]
}

// "Isaiah 40:6" beside "Isaiah 40:7" is just "40:6"; from another work or chapter, the whole of it. A note on the
// whole focus is always "focus 2".
export function shortCite(cite = "", from = "") {
  if (cite.startsWith("focus ")) return cite
  const split = splitCite
  const [ book, rest ] = split(cite), [ fromBook ] = split(from)
  return book && book === fromBook ? rest : cite
}

// A reference where room is short: a long title or name, which CSS cuts short, and its last part ("1:6"), which tells
// it from its neighbours and is never cut. A short one ("Isaiah 40:6", "focus 2") is left as it is.
export function condensedCite(cite = "") {
  const [ name, at ] = splitCite(cite)
  if (name.length <= 12) return escapeHtml(cite)
  return `<span class="ref-name">${escapeHtml(name)}</span> <span class="ref-at">${escapeHtml(at)}</span>`
}

// A row's passage as it's shown again elsewhere (the pop-ups and Compare's card): a thread's as its entry sets it, its
// verses numbered with what's left out marked, or only the first of them; otherwise its words. The class goes with it.
export function passageMarkup(passage, { first = false, classes = "" } = {}) {
  const thread = passage?.classList.contains("rr-thread-passage")
  const html = !thread ? escapeHtml(passage?.textContent.trim() ?? "")
    : first ? passage.querySelector(".rr-verse").outerHTML : passage.innerHTML
  return html && `<p class="${[ "rr-passage", thread && "rr-thread-passage", classes ].filter(Boolean).join(" ")}">${html}</p>`
}

// The label ids a row's note carries.
export function labelIdsOf(row) { return (row?.querySelector("[data-label-ids]")?.dataset.labelIds || "").split(" ").filter(Boolean) }

export const escapeHtml = text => String(text).replace(/[&<>"]/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c])
