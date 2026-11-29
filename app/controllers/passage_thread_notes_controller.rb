# A thread's note: an always-open editor that autosaves, as a passage's does (see UnitNotesController). It is saved to
# the thread's own focus, and is the one note the thread may have. Clearing the editor deletes it; the thread stays.
class PassageThreadNotesController < ApplicationController
  include ThreadScoped

  before_action :set_thread
  before_action :set_note

  def show
    @frame = editor_frame
  end

  def update
    @note ||= @focus.notes.build(passage_thread: @thread)
    @note.content = params.expect(note: [ :content ])[:content]

    if save_note
      noted = true
    else
      @note.destroy! if @note.persisted?
      noted = false
    end

    response.set_header "X-Noted", noted.to_s
    response.set_header "X-Note-Id", @note.id.to_s if noted
    respond_to { |format| format.turbo_stream }
  end

  private

  def set_note = @note = @thread.note

  # The notes page loads each of its editors into the one frame (note_editor); the reader's thread tab has its own.
  def editor_frame = request.headers["Turbo-Frame"] == "note_editor" ? "note_editor" : "thread_note_editor"

  # Two first saves at once: the second finds the first's note (the unique index on the thread) and updates it.
  def save_note
    @note.save
  rescue ActiveRecord::RecordNotUnique
    existing = @thread.reload.note or raise
    existing.content = @note.content
    @note = existing
    @note.save
  end
end
