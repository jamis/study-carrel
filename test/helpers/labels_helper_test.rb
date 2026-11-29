require "test_helper"

class LabelsHelperTest < ActionView::TestCase
  include ReadingsHelper

  setup do
    load_isaiah
    @focus = users(:one).foci.start!(title: "Holy")
    @thread = PassageThread.start!(@focus, verse(3)).tap { it.add!(verse(4)); it.add!(verse(6)) }
    @thread_note = @focus.notes.create!(passage_thread: @thread, content: "One point")
    @verse_note = @focus.notes.create!(unit: verse(8), content: "A verse")
  end

  test "a thread's note is spoken of by its reference" do
    assert_equal "Isaiah 40:3–4, 6", note_ref(@thread_note)
  end

  test "beside a note in the same book a reference is just its chapter and verses" do
    assert_equal "40:3–4, 6", short_note_ref(@thread_note, from: @verse_note)
    assert_equal "40:8", short_note_ref(@verse_note, from: @thread_note)
  end

  test "an unnamed group is described by a thread's note too" do
    label = @thread_note.group_with!(@verse_note)
    assert_match "like Isaiah 40:3–4, 6", label_title(Label.find(label.id))
  end
end
