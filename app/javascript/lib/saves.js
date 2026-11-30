// The saves under way, by the autosave key of what's saved, so an editor about to load the same thing can wait for them
// rather than show it as it was before (see focus_sheet_controller's thread editor).
const underway = new Map()

export function track(key, saving) {
  underway.set(key, saving)
  saving.finally(() => { if (underway.get(key) === saving) underway.delete(key) })
  return saving
}

export async function settled(key) {
  while (underway.has(key)) await underway.get(key)
}

// Text that didn't save waits in sessionStorage for its editor to open again (see autosave_controller).
export const unsavedKey = (param, key) => `unsaved-${param}:${key}`

export function hasUnsaved(param, key) {
  try { return sessionStorage.getItem(unsavedKey(param, key)) != null } catch { return false }
}
