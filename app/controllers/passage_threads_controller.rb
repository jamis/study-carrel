# Starting, closing and reopening a thread, from the reader. Answers with the thread as the reader's script reads it.
class PassageThreadsController < ApplicationController
  include ThreadScoped

  before_action :set_thread, only: %i[close reopen]
  before_action :set_unit, if: -> { action_name == "create" || params[:unit_id].present? }

  # Starts one on the verse you're on, closing the open one.
  def create
    render_thread PassageThread.start_retrying!(@focus, @unit), status: :created
  end

  def close
    @thread.close! if @thread.open?
    render_thread @thread
  end

  # Opens it again, closing the open one, and puts the verse you're on in it if one is given.
  def reopen
    @thread.reopen!(add: @unit)
    render_thread @thread
  end
end
