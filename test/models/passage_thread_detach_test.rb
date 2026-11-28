require "test_helper"

# Threads when their verses go (a text revised, a text deleted, a load that drops a line): the thread keeps what's left;
# losing every verse sets its note aside like any other; one with no note and no verses is dropped.
class PassageThreadDetachTest < ActiveSupport::TestCase
  setup do
    load_isaiah
    @user = users(:one)
    @focus = @user.foci.start!(title: "Holy")
    @thread = PassageThread.start!(@focus, verse(3))
    [ 4, 5 ].each { @thread.add!(verse(it)) }
  end

  def gone(*numbers) = Unit.where(id: numbers.map { verse(it).id })

  test "losing some of its verses leaves the thread and its note with the rest" do
    note = @thread.create_note!(focus: @focus, content: "Together")
    DetachedNote.set_aside!(gone(3, 5), reason: "revised")
    Unit.where(id: gone(3, 5).select(:id)).delete_all

    assert_equal [ 4 ], @thread.reload.units.map(&:number)
    assert Note.exists?(note.id)
    assert_equal 0, DetachedNote.count
  end

  test "losing every verse sets the note aside, citing and quoting all of them" do
    labelled = @thread.create_note!(focus: @focus, content: "Together")
    labelled.label!("one point")
    ids = gone(3, 4, 5)
    DetachedNote.set_aside!(ids, reason: "deleted")

    assert_not PassageThread.exists?(@thread.id)
    assert_not Note.exists?(labelled.id)
    detached = DetachedNote.sole
    assert_equal @focus, detached.focus
    assert_equal "Isaiah 40:3–5", detached.citation
    assert_equal "Isaiah", detached.work_title
    assert_equal [ 3, 4, 5 ].map { verse(it).body }.join(" "), detached.passage
    assert_equal [ "one point" ], detached.label_names
    assert_includes detached.content.to_plain_text, "Together"
    assert_equal "deleted", detached.reason
  end

  test "a gap in the verses shows in the citation" do
    @thread.remove!(verse(4))
    @thread.add!(verse(7))
    @thread.create_note!(focus: @focus, content: "Together")
    DetachedNote.set_aside!(gone(3, 5, 7), reason: "revised")
    assert_equal "Isaiah 40:3, 5, 7", DetachedNote.sole.citation
  end

  test "losing every verse of a thread with no note just drops it" do
    DetachedNote.set_aside!(gone(3, 4, 5), reason: "revised")
    assert_not PassageThread.exists?(@thread.id)
    assert_equal 0, DetachedNote.count
  end

  test "a closed thread is treated the same" do
    @thread.create_note!(focus: @focus, content: "Together")
    @thread.close!
    DetachedNote.set_aside!(gone(3, 4, 5), reason: "revised")
    assert_equal 1, DetachedNote.count
    assert_not PassageThread.exists?(@thread.id)
  end

  test "a verse's own note is set aside on its own, apart from the thread" do
    own = @focus.notes.create!(unit: verse(3), content: "Mine")
    @thread.create_note!(focus: @focus, content: "Together")
    DetachedNote.set_aside!(gone(3), reason: "revised")
    assert_not Note.exists?(own.id)
    assert_equal 1, DetachedNote.count
    assert_equal [ 4, 5 ], @thread.reload.units.map(&:number)
  end

  test "a re-split that would drop a sentence a thread holds keeps it, as it does for a note" do
    work = TextLoader.new("work: Walden\nunit: sentence\ngroup: paragraph\n\nsection: 2\nlabel: Where\n1.1 One.\n1.2 Two.\n2.1 Three.\n").load
    units = work.sections.first.units.to_a
    thread = PassageThread.start!(@focus, units[2])
    TextLoader.new("work: Walden\nunit: sentence\ngroup: paragraph\n\nsection: 2\nlabel: Where\n1.1 One.\n1.2 Two.\n").load
    assert Unit.exists?(units[2].id)
    assert_equal [ units[2].id ], thread.reload.units.map(&:id)
  end
end
