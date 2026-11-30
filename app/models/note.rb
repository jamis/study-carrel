class Note < ApplicationRecord
  # A free note has no unit and no thread: it's on the focus as a whole, not on a passage. A thread's note has no unit
  # of its own either, but it is on its thread's verses.
  belongs_to :unit, optional: true
  # Writing or clearing a thread's note counts as a change to the thread (see PassageThread::STALE_AFTER).
  belongs_to :passage_thread, optional: true, touch: true
  belongs_to :focus

  has_many :note_labels, dependent: :destroy
  has_many :labels, through: :note_labels

  has_rich_text :content

  validates :content, presence: true
  validates :unit_id, uniqueness: { scope: :focus_id }, allow_nil: true

  before_create :take_number, if: :free?

  scope :chronological, -> { order(:created_at, :id) }
  scope :free, -> { where(unit_id: nil, passage_thread_id: nil) }

  # The unit a note is placed by: its own, or its thread's first verse.
  FIRST_UNIT_OF_THREAD = "(SELECT u.id FROM passage_thread_units ptu JOIN units u ON u.id = ptu.unit_id " \
                         "WHERE ptu.passage_thread_id = notes.passage_thread_id ORDER BY u.number LIMIT 1)".freeze
  # Notes on passages and on threads, joined to where they sit (units, sections, works). Free notes drop out.
  scope :placed, -> {
    joins("JOIN units ON units.id = COALESCE(notes.unit_id, #{FIRST_UNIT_OF_THREAD})")
      .joins("JOIN sections ON sections.id = units.section_id").joins("JOIN works ON works.id = sections.work_id")
  }

  def free? = unit_id.nil? && passage_thread_id.nil?

  # Puts the note on its owner's label of that name (found ignoring case, or made), and returns the label. A blank name
  # is refused.
  def label!(name)
    name = Label.normalize_value_for(:name, name)
    transaction do
      label = name ? focus.user.labels.find_or_create_by!(name:) : focus.user.labels.create!(name:)
      note_labels.find_or_create_by!(label:)
      label
    end
  end

  # Puts the note on one of its owner's labels, named or not. In one transaction (SQLite's are IMMEDIATE), so a second
  # request finds the first one's row rather than racing it into the unique index.
  def join!(label)
    transaction { note_labels.find_or_create_by!(label:) }
    label
  end

  # A new unnamed label holding this note and another found to go with it, known by this one.
  def group_with!(other)
    transaction do
      label = focus.user.labels.create!(example_note: self)
      note_labels.create!(label:)
      other.note_labels.create!(label:)
      label
    end
  end

  def unlabel!(label) = note_labels.find_by(label:)&.destroy!

  private

  # A free note is spoken of by number ("focus 2"): the next its focus hands out, never one a deleted note had.
  def take_number
    Focus.where(id: focus_id).update_all("free_notes_numbered = free_notes_numbered + 1")
    self.number = Focus.where(id: focus_id).pick(:free_notes_numbered)
  end
end
