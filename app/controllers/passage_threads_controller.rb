# Starting, closing and reopening a thread, from the reader. Answers with the thread as the reader's script reads it.
class PassageThreadsController < ApplicationController
  include ThreadScoped

  before_action :set_thread, only: %i[close reopen]
  before_action :set_unit, if: -> { action_name == "create" || params[:unit_id].present? }

  # Starts one on the verse you're on, closing the open one (discarding it, if it has no note).
  def create
    render_thread PassageThread.start_retrying!(@focus, @unit), status: :created
  end

  # Answers with no thread if, having no note, it was discarded.
  def close
    render_thread @thread.close!
  end

  # Opens it again, closing the open one, and puts the verse you're on in it if one is given.
  def reopen
    @thread.reopen!(add: @unit)
    # From the notes page it's a plain form: on to the reader, at the thread's last verse.
    return render_thread(@thread) unless params[:back] == "notes"

    unit = @thread.last_unit
    redirect_to reading_path(unit.section.work.slug, unit.section.number, unit.number)
  end
end
