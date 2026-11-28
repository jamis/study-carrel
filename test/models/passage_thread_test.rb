require "test_helper"

class PassageThreadTest < ActiveSupport::TestCase
  setup do
    load_isaiah
    @focus = users(:one).foci.start!(title: "Holy")
    @other = users(:one).foci.start!(title: "Mercy")
  end

  def other_chapter(number) = Unit.joins(section: :work).find_by!(works: { slug: "isaiah-kjv" }, sections: { number: 41 }, number:)

  test "a thread starts with the verse you're on, open" do
    thread = PassageThread.start!(@focus, verse(3))
    assert thread.open?
    assert_equal [ verse(3) ], thread.units.to_a
    assert_equal thread, @focus.passage_threads.open.first
  end

  test "only one thread is open per focus: starting another closes the first" do
    first = PassageThread.start!(@focus, verse(3))
    second = PassageThread.start!(@focus, verse(8))
    assert first.reload.closed?
    assert second.open?
    assert_equal 1, @focus.passage_threads.open.count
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
    thread = PassageThread.start!(@focus, verse(3))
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
    first = PassageThread.start!(@focus, verse(3))
    first.close!
    assert first.closed?
    assert_not_nil first.closed_at

    second = PassageThread.start!(@focus, verse(8))
    first.reopen!(add: verse(4))
    assert first.reload.open?
    assert second.reload.closed?
    assert_equal [ 3, 4 ], first.units.map(&:number)
  end

  test "reopening one that is open, or refusing a verse from elsewhere, leaves it as it was" do
    thread = PassageThread.start!(@focus, verse(3))
    thread.close!
    assert_raises(PassageThread::Refused) { thread.reopen!(add: other_chapter(1)) }
    assert thread.reload.closed?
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
