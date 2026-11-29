# Adding the verse you're on to an open thread, or taking it out. Taking out the last verse of a thread with no note
# deletes the thread (the answer's thread is then null).
class PassageThreadUnitsController < ApplicationController
  include ThreadScoped

  before_action :set_thread, :set_unit

  def create
    render_thread @thread.add!(@unit)
  end

  def destroy
    render_thread @thread.remove!(@unit)
  end

  private

  # The verse is named in the path when taking it out, in the body when adding it.
  def set_unit = @unit = Unit.visible_to(Current.user).find(params[:unit_id] || params[:id])
end
