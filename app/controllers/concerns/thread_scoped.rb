# What the thread controllers share: everything is under one of the reader's own foci (anyone else's is a 404, from the
# query), not necessarily the current one. An archived focus is read-only. Refusals of the thread's rules are a 422.
module ThreadScoped
  extend ActiveSupport::Concern

  included do
    before_action :set_focus
    before_action :refuse_archived_focus, unless: -> { request.get? || request.head? }
    rescue_from(PassageThread::Refused) { |error| render json: { error: error.message }, status: :unprocessable_entity }
  end

  private

  def set_focus = @focus = Current.user.foci.find(params[:focus_id])
  def set_thread = @thread = @focus.passage_threads.find(params[:thread_id] || params[:id])
  def set_unit = @unit = Unit.visible_to(Current.user).find(params[:unit_id])

  def render_thread(thread, status: :ok)
    render json: { thread: thread&.reader_state }, status:
  end
end
