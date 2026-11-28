# A note, or a kept passage's remark, set aside because its passage is gone: the user revised their own text and the
# sentence no longer exists, or deleted the text. It keeps a frozen copy of the citation and the passage, its original
# times, its focus (none for a kept remark, which belongs to no focus) and its named labels' names. Nothing is lost when a
# text changes.
class DetachedNote < ApplicationRecord
  REASONS = { "revised" => "the text was revised", "deleted" => "the text was deleted" }.freeze

  belongs_to :user
  belongs_to :focus, optional: true

  has_rich_text :content

  validates :reason, inclusion: { in: REASONS.keys }

  scope :ordered, -> { order(:created_at, :id) }

  # Sets aside every note and remarked keep on the given units, before the units are changed or deleted: a note's rich
  # text moves to its detached note rather than being copied. Keeps without a remark are dropped, as are visits, and a
  # focus whose place was one of them forgets it. The units themselves are left to the caller.
  def self.set_aside!(units, reason:)
    units = units.includes(section: :work).index_by(&:id)
    transaction do
      label_ids = []
      Note.where(unit_id: units.keys).includes(:focus, :rich_text_content, :labels).find_each do |note|
        label_ids.concat(note.label_ids)
        detach(note, frozen(units[note.unit_id], reason, note))
      end
      label_ids.concat(set_aside_threads!(units, reason))
      Label.where(id: label_ids).unused.delete_all
      Keep.where(unit_id: units.keys).find_each do |keep|
        create!(user: keep.user, kept: true, content: "<p>#{ERB::Util.html_escape(keep.remark)}</p>", **frozen(units[keep.unit_id], reason, keep)) if keep.remark
        keep.delete
      end
      Visit.where(unit_id: units.keys).delete_all
      Focus.where(last_unit_id: units.keys).update_all(last_unit_id: nil)
    end
  end

  # A thread losing some of its verses keeps the rest. One losing them all has its note set aside (citing and quoting
  # every verse it had, gaps and all), or, with no note, is dropped. Returns the ids of the labels the notes carried.
  def self.set_aside_threads!(units, reason)
    label_ids = []
    PassageThread.where(id: PassageThreadUnit.where(unit_id: units.keys).select(:passage_thread_id))
                 .includes(:units, note: [ :focus, :rich_text_content, :labels ]).find_each do |thread|
      # (find_each batches by id, so the shrinking subselect above is safe.)
      PassageThreadUnit.where(passage_thread_id: thread.id, unit_id: units.keys).delete_all
      next if thread.units.any? { !units.key?(it.id) }

      if (note = thread.note)
        label_ids.concat(note.label_ids)
        detach(note, { citation: thread.reference, work_title: thread.section.work.title, passage: thread.units.map(&:body).join(" "),
                       reason:, noted_at: note.created_at, edited_at: note.updated_at })
      end
      thread.reload.destroy!
    end
    label_ids
  end
  private_class_method :set_aside_threads!

  # Moves a note's rich text to a new detached note, then deletes the note (its labels go with it, on delete cascade).
  def self.detach(note, frozen)
    detached = create!(user: note.focus.user, focus: note.focus, label_names: note.labels.filter_map(&:name).sort_by(&:downcase), **frozen)
    note.rich_text_content&.update_columns(record_type: name, record_id: detached.id)
    Note.where(id: note.id).delete_all
  end
  private_class_method :detach

  def self.frozen(unit, reason, record)
    { citation: unit.reference, work_title: unit.section.work.title, passage: unit.body, reason:,
      noted_at: record.created_at, edited_at: record.updated_at }
  end
  private_class_method :frozen

  def why = REASONS.fetch(reason)
end
