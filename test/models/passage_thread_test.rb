require "test_helper"

class PassageThreadTest < ActiveSupport::TestCase
  setup do
    load_isaiah
    @focus = users(:one).foci.start!(title: "Holy")
    @other = users(:one).foci.start!(title: "Mercy")
  end

  def other_chapter(number) = Unit.joins(section: :work).find_by!(works: { slug: "isaiah-kjv" }, sections: { number: 41 }, number:)
  def noted(thread) = thread.tap { it.create_note!(focus: it.focus, content: "One point") }
  def thread_with(first, *rest) = PassageThread.start!(@focus, verse(first)).tap { |thread| rest.each { thread.add!(verse(it)) } }

  test "a thread starts with the verse you're on, open" do
    thread = PassageThread.start!(@focus, verse(3))
    assert thread.open?
    assert_equal [ verse(3) ], thread.units.to_a
    assert_equal thread, @focus.passage_threads.open.first
  end

  test "only one thread is open per focus: starting another closes the first, if it has a note" do
    first = noted(PassageThread.start!(@focus, verse(3)))
    second = PassageThread.start!(@focus, verse(8))
    assert first.reload.closed?
    assert second.open?
    assert_equal 1, @focus.passage_threads.open.count
  end

  test "starting another discards the open one if it has no note" do
    first = PassageThread.start!(@focus, verse(3))
    second = PassageThread.start!(@focus, verse(8))
    assert_not PassageThread.exists?(first.id)
    assert_equal [ second ], @focus.passage_threads.to_a
  end

  test "each focus keeps its own open thread" do
    mine = PassageThread.start!(@focus, verse(3))
    theirs = PassageThread.start!(@other, verse(3))
    assert mine.reload.open?
    assert theirs.open?
  end

  test "the database refuses a second open thread on a focus" do
    PassageThread.start!(@focus, verse(3))
    assert_raises(ActiveRecord::RecordNotUnique) { @focus.passage_threads.create! }
  end

  test "verses are added and taken out, and read in unit order whatever the order they came in" do
    thread = PassageThread.start!(@focus, verse(20))
    thread.add!(verse(17))
    thread.add!(verse(18))
    assert_equal [ 17, 18, 20 ], thread.units.map(&:number)
    thread.remove!(verse(18))
    assert_equal [ 17, 20 ], thread.reload.units.map(&:number)
  end

  test "adding a verse already in the thread changes nothing" do
    thread = PassageThread.start!(@focus, verse(3))
    thread.add!(verse(3))
    assert_equal 1, thread.units.count
  end

  test "a thread stays within one section" do
    thread = PassageThread.start!(@focus, verse(3))
    assert_raises(PassageThread::Refused) { thread.add!(other_chapter(1)) }
    assert_equal [ verse(3) ], thread.reload.units.to_a
  end

  test "a closed thread takes no verses until it is reopened" do
    thread = noted(PassageThread.start!(@focus, verse(3)))
    thread.close!
    assert_raises(PassageThread::Refused) { thread.add!(verse(4)) }
  end

  test "the last verse of a thread with a note can't be taken out" do
    thread = PassageThread.start!(@focus, verse(3))
    thread.create_note!(focus: @focus, content: "One point")
    assert_raises(PassageThread::Refused) { thread.remove!(verse(3)) }
    assert_equal 1, thread.reload.units.count
  end

  test "taking the last verse out of a thread with no note deletes it" do
    thread = PassageThread.start!(@focus, verse(3))
    assert_nil thread.remove!(verse(3))
    assert_not PassageThread.exists?(thread.id)
  end

  test "taking out a verse that isn't in the thread changes nothing" do
    thread = PassageThread.start!(@focus, verse(3))
    thread.remove!(verse(9))
    assert_equal 1, thread.reload.units.count
  end

  test "close and reopen; reopening closes the thread that's open, and can add the verse you're on" do
    first = noted(PassageThread.start!(@focus, verse(3)))
    assert_equal first, first.close!
    assert first.closed?
    assert_not_nil first.closed_at

    second = noted(PassageThread.start!(@focus, verse(8)))
    first.reopen!(add: verse(4))
    assert first.reload.open?
    assert second.reload.closed?
    assert_equal [ 3, 4 ], first.units.map(&:number)
  end

  test "reopening discards the open one if it has no note" do
    first = noted(PassageThread.start!(@focus, verse(3)))
    first.close!
    second = PassageThread.start!(@focus, verse(8))
    first.reopen!
    assert_not PassageThread.exists?(second.id)
    assert first.reload.open?
  end

  test "closing a thread with no note discards it, open or closed" do
    thread = PassageThread.start!(@focus, verse(3))
    assert_nil thread.close!
    assert_not PassageThread.exists?(thread.id)

    cleared = noted(PassageThread.start!(@focus, verse(3)))
    cleared.close!
    cleared.note.destroy!
    assert_nil cleared.close!
    assert_not PassageThread.exists?(cleared.id)
  end

  test "closing a closed thread leaves its closing time alone" do
    thread = noted(PassageThread.start!(@focus, verse(3)))
    thread.close!
    closed_at = thread.reload.closed_at
    travel 1.hour
    thread.close!
    assert_equal closed_at, thread.reload.closed_at
  end

  test "reopening one that is open, or refusing a verse from elsewhere, leaves it as it was" do
    thread = noted(PassageThread.start!(@focus, verse(3)))
    thread.close!
    assert_raises(PassageThread::Refused) { thread.reopen!(add: other_chapter(1)) }
    assert thread.reload.closed?
  end

  # --- going stale

  test "the sweep drops threads with no note left untouched for twelve hours, open or closed" do
    open = PassageThread.start!(@focus, verse(3))
    closed = noted(PassageThread.start!(@other, verse(3)))
    closed.close!
    closed.note.destroy!
    travel 12.hours + 1.minute
    PassageThread.sweep!
    assert_not PassageThread.exists?(open.id)
    assert_not PassageThread.exists?(closed.id)
  end

  test "the sweep keeps a thread with a note, however old, and a fresh one with none" do
    old = noted(PassageThread.start!(@focus, verse(3)))
    travel 30.days
    fresh = PassageThread.start!(@other, verse(3))
    travel 11.hours
    PassageThread.sweep!
    assert PassageThread.exists?(old.id)
    assert PassageThread.exists?(fresh.id)
    assert_equal "One point", old.reload.note.content.to_plain_text
  end

  test "adding or taking out a verse, and writing or clearing the note, starts its twelve hours again" do
    thread = PassageThread.start!(@focus, verse(3))
    changes = [
      -> { thread.add!(verse(4)) },
      -> { thread.remove!(verse(4)) },
      -> { noted(thread) },
      -> { thread.note.update!(content: "Said better") },
      -> { thread.note.destroy! }
    ]
    changes.each do |change|
      travel 11.hours
      change.call
      assert_in_delta Time.current, thread.reload.updated_at, 1.second
    end
  end

  test "lasting leaves out the stale ones the sweep hasn't got to" do
    kept = noted(PassageThread.start!(@focus, verse(3)))
    stale = PassageThread.start!(@other, verse(3))
    travel 13.hours
    assert_equal [ kept ], PassageThread.lasting.to_a
    assert PassageThread.exists?(stale.id)
  end

  # --- switching focus

  test "making a focus current discards the others' open threads that have no note" do
    bare = PassageThread.start!(@focus, verse(3))
    third = users(:one).foci.start!(title: "Third")
    assert_not PassageThread.exists?(bare.id)

    mine = PassageThread.start!(third, verse(3))
    theirs = PassageThread.start!(users(:two).foci.start!(title: "Theirs"), verse(3))
    kept = noted(PassageThread.start!(@focus, verse(8)))
    third.make_current!
    assert PassageThread.exists?(mine.id), "its own stays"
    assert PassageThread.exists?(theirs.id), "another reader's stays"
    assert kept.reload.open?
  end

  test "changing a focus without switching keeps its thread" do
    thread = PassageThread.start!(@focus, verse(3))
    @other.update!(title: "Mercies")
    assert PassageThread.exists?(thread.id)
  end

  test "consecutive verses flow together, a gap starting a new flow" do
    thread = thread_with(17, 18, 20)
    assert_equal [ [ 17, 18 ], [ 20 ] ], thread.flows.map { |flow| flow.map(&:number) }
    assert_equal [ false, true, false ], thread.reader_state[:verses].map { it[:joins] }
  end

  test "sentences flow together within a paragraph, a new paragraph starting a new flow" do
    verse(17).section.work.update!(unit_name: "sentence")
    { 17 => 1, 18 => 1, 19 => 2 }.each { |number, paragraph| verse(number).update!(paragraph:, sentence: number) }
    assert_equal [ [ 17, 18 ], [ 19 ] ], thread_with(17, 18, 19).flows.map { |flow| flow.map(&:number) }
  end

  test "a unit with line breaks flows with neither the one before nor the one after" do
    verse(18).update!(body: "Roses are red,\nviolets are blue.")
    assert_equal [ [ 17 ], [ 18 ], [ 19, 20 ] ], thread_with(17, 18, 19, 20).flows.map { |flow| flow.map(&:number) }
  end

  test "stanzas and whole paragraphs never flow together, even without line breaks" do
    thread = thread_with(17, 18)
    %w[stanza paragraph].each do |unit_name|
      verse(17).section.work.update!(unit_name:)
      assert_equal [ [ 17 ], [ 18 ] ], PassageThread.find(thread.id).flows.map { |flow| flow.map(&:number) }, unit_name
    end
  end

  test "its verses read as runs: 17–18, 20" do
    thread = PassageThread.start!(@focus, verse(17))
    [ 18, 20 ].each { thread.add!(verse(it)) }
    assert_equal "17–18, 20", thread.verses_label
    assert_equal "Isaiah 40:17–18, 20", thread.reference
    thread.add!(verse(19))
    assert_equal "17–20", thread.verses_label
  end

  test "its first verse and section" do
    thread = PassageThread.start!(@focus, verse(8))
    thread.add!(verse(3))
    assert_equal verse(3), thread.first_unit
    assert_equal verse(3).section, thread.section
  end

  test "deleting a focus takes its threads, and the units in them, with it" do
    thread = PassageThread.start!(@focus, verse(3))
    thread.create_note!(focus: @focus, content: "Gone with it")
    @focus.destroy!
    assert_not PassageThread.exists?(thread.id)
    assert_equal 0, PassageThreadUnit.where(passage_thread_id: thread.id).count
    assert_equal 0, Note.where(passage_thread_id: thread.id).count
  end

  test "a thread's note is a real note: not free, and it takes no number" do
    free = @focus.notes.create!(content: "Across")
    thread = PassageThread.start!(@focus, verse(3))
    note = thread.create_note!(focus: @focus, content: "One point")
    assert_not note.free?
    assert_nil note.number
    assert_equal [ free ], @focus.notes.free.to_a
    assert_equal 1, @focus.reload.free_notes_numbered
    assert_equal [ free ], @focus.free_notes.to_a
  end

  test "a thread has at most one note" do
    thread = PassageThread.start!(@focus, verse(3))
    thread.create_note!(focus: @focus, content: "One point")
    assert_raises(ActiveRecord::RecordNotUnique) { @focus.notes.create!(passage_thread: thread, content: "Another") }
  end

  test "a thread note sorts by its first verse, before a single-verse note on that same verse" do
    single = @focus.notes.create!(unit: verse(3), content: "Just 3")
    late = @focus.notes.create!(unit: verse(20), content: "Late")
    thread = PassageThread.start!(@focus, verse(8))
    thread.add!(verse(3))
    note = thread.create_note!(focus: @focus, content: "Together")
    free = @focus.notes.create!(content: "Across")
    assert_equal [ note, single, late ], @focus.notes_in_reading_order.to_a
    assert_equal [ note, single, late, free ], @focus.notes_for_reread
  end

  test "a thread note counts on the focus's card and names the work of its first verse" do
    thread = PassageThread.start!(@focus, verse(3))
    thread.create_note!(focus: @focus, content: "Together")
    @focus.notes.create!(unit: verse(5), content: "Single")
    assert_equal({ @focus.id => 2 }, users(:one).foci.note_counts)
    assert_equal({ @focus.id => [ [ "Isaiah", 2 ] ] }, users(:one).foci.works_read)
  end

  test "a thread with no note isn't counted" do
    PassageThread.start!(@focus, verse(3))
    assert_equal({}, users(:one).foci.note_counts)
    assert_equal({}, users(:one).foci.works_read)
  end
end
