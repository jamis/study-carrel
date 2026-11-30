# A thread gathers verses that make one point, possibly with gaps ("37–38, 40"), so that one note can be written on
# them together. It stays within one section. A focus has at most one open thread (the partial unique index); closed
# ones can be reopened. It lasts only with a note: one without is discarded on closing (so on starting or reopening
# another) or on switching focus, and swept once left untouched. A thread's note is a real Note, with no unit of its
# own. (Named PassageThread: a Thread model would shadow Ruby's. The interface says "thread".)
class PassageThread < ApplicationRecord
  # A change the thread's rules refuse: a verse from another section, a closed thread, the last verse of one with a note.
  class Refused < StandardError; end

  # How long a thread with no note is left, counted from the last change to its verses or its note.
  STALE_AFTER = 12.hours

  belongs_to :focus
  has_many :passage_thread_units, dependent: :delete_all
  # In unit order, whatever order the verses came in.
  has_many :units, -> { order(:number) }, through: :passage_thread_units
  # Destroyed with it (not left to the foreign key) so that its labels, once unused, go too.
  has_one :note, dependent: :destroy

  scope :open, -> { where(closed_at: nil) }
  scope :closed, -> { where.not(closed_at: nil) }
  scope :noteless, -> { where.missing(:note) }
  # Untouched too long to keep without a note (updated_at moves with its verses and its note: see their touches).
  scope :stale, -> { noteless.where(updated_at: ...STALE_AFTER.ago) }
  # Those still to be shown: all but the stale ones, which the sweep may not have got to.
  scope :lasting, -> { where(id: Note.where.not(passage_thread_id: nil).select(:passage_thread_id)).or(where(updated_at: STALE_AFTER.ago..)) }

  # Run hourly (config/recurring.yml). In one transaction (SQLite's are IMMEDIATE), so no note can arrive between a
  # thread being found without one and its going.
  def self.sweep! = transaction { stale.destroy_all }

  # Starts a thread on the verse you're on, closing the focus's open one.
  def self.start!(focus, unit)
    transaction do
      focus.passage_threads.open.find_each(&:close!)
      focus.passage_threads.create!.tap { it.passage_thread_units.create!(unit:) }
    end
  end

  def open? = closed_at.nil?
  def closed? = !open?

  # Closes it, keeping it for its note. With none there is nothing to keep: it's discarded, and nil returned. (One
  # already closed, its note since cleared, goes the same way.)
  def close!
    transaction do
      if reload_note
        update!(closed_at: Time.current) if open?
        self
      else
        destroy!
        nil
      end
    end
  end

  # Starts one, closing the focus's open thread. Should two requests collide on the unique index (SQLite's writes are
  # serialized, so this is a belt-and-braces), the second tries again, now finding the first's to close.
  def self.start_retrying!(focus, unit)
    attempts = 0
    begin
      start!(focus, unit)
    rescue ActiveRecord::RecordNotUnique
      retry if (attempts += 1) < 2
      raise
    end
  end

  # Opens it again, closing the focus's open thread, and puts the verse you're on in it.
  def reopen!(add: nil)
    transaction do
      check_section!(add) if add
      focus.passage_threads.open.where.not(id:).find_each(&:close!)
      update!(closed_at: nil)
      add!(add) if add
    end
  end

  def add!(unit)
    raise Refused, "a closed thread takes no verses" if closed?

    check_section!(unit)
    passage_thread_units.find_or_create_by!(unit:)
    touch
    units.reset
    self
  end

  # Takes a verse out. The last of a thread with a note can't go (close it instead); the last of one without deletes
  # the thread and returns nil.
  def remove!(unit)
    raise Refused, "a closed thread keeps its verses" if closed?
    return self unless passage_thread_units.exists?(unit:)

    if passage_thread_units.count == 1
      raise Refused, "close the thread instead of taking out its last verse" if note

      destroy!
      return nil
    end
    passage_thread_units.where(unit:).delete_all
    touch
    units.reset
    self
  end

  # The thread as the reader's script gets it (JSON), with its verses' first lines (and whether each has a note of its
  # own) and a preview of its note.
  def reader_state
    noted = focus.notes.where(unit_id: units.map(&:id)).pluck(:unit_id).to_set
    joined = flows.flat_map { it.drop(1) }.to_set
    {
      id:, open: open?, closed_at: closed_at&.iso8601(3), lasts_ms:, verses_label:, reference:,
      verses: units.map do
        { id: it.id, number: it.number, label: it.label, text: it.body.truncate(160), noted: noted.include?(it.id), joins: joined.include?(it) }
      end,
      note: note&.content&.to_plain_text&.squish&.truncate(200)
    }
  end

  def first_unit = units.first
  def last_unit = units.last

  # The verses as runs, each an array of consecutive units: where one ends and the next begins is a gap.
  def runs = units.chunk_while { |a, b| b.number == a.number + 1 }.to_a
  def section = first_unit&.section

  # The runs as they're set on the page, each flow a paragraph of verses run together. Only verses and sentences run
  # together (a stanza or a whole paragraph stands alone); a new paragraph of prose starts a new flow, and a unit with
  # line breaks of its own is one to itself.
  def flows
    return units.map { [ it ] } unless section&.work&.flowing?

    runs.flat_map do |run|
      run.chunk_while { |a, b| a.paragraph == b.paragraph && [ a, b ].none? { it.body.include?("\n") } }.to_a
    end
  end

  # What is left out between each run and the next, as verse labels: "39", or "5–9". (A thread's whole section is read
  # for the numbers between.)
  def gap_labels
    pairs = runs.each_cons(2).to_a
    return [] if pairs.empty?

    by_number = section.units.index_by(&:number)
    name = ->(number) { by_number[number]&.label || number.to_s }
    pairs.map do |before, after|
      low, high = before.last.number + 1, after.first.number - 1
      low == high ? name.(low) : "#{name.(low)}–#{name.(high)}"
    end
  end

  # "37–38, 40": the verses as runs, in order.
  def verses_label
    runs.map { |run| run.one? ? run.first.label : "#{run.first.label}–#{run.last.label}" }.join(", ")
  end

  # "Jeremiah 32:37–38, 40"
  def reference = section&.reference(verses_label)

  private

  # How long it has left, were it to have no note.
  def lasts_ms = [ ((updated_at + STALE_AFTER - Time.current) * 1000).round, 0 ].max

  def check_section!(unit)
    here = section
    raise Refused, "a thread stays within one section" if here && unit.section_id != here.id
  end
end
