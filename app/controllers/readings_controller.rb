class ReadingsController < ApplicationController
  include RequiresFocus

  def show
    work = Work.visible_to(Current.user).find_by!(slug: params[:slug])
    @section = work.sections.find_by!(number: params[:section])
    @units = @section.units.to_a
    @current = (params[:number] ? @units.find { |u| u.number == params[:number].to_i } : resume_unit || @units.first) or
      raise ActiveRecord::RecordNotFound
    @previous_section = @section.previous_section
    @next_section = @section.next_section
    @notes_by_unit = @focus.notes.where(unit: @units).index_by(&:unit_id)
    @free_notes = @focus.notes.free.includes(:rich_text_content).order(created_at: :desc, id: :desc).to_a
    # What the reader's script needs of threads: this section's, and the open one (which may be in another section).
    threads = @focus.passage_threads.lasting.includes(note: :rich_text_content, units: { section: :work })
    @threads = threads.where(id: PassageThreadUnit.where(unit: @units).select(:passage_thread_id)).order(:id).to_a
    @open_thread = threads.open.first
    @other_foci = Current.user.foci.others.exists?
    @kept = Current.user.keeps.where(unit: @units).pluck(:unit_id, :remark).to_h { |id, remark| [ id, remark.to_s ] }
  end

  private

  def resume_unit = @units.find { |u| u.id == @focus.last_unit_id }
end
