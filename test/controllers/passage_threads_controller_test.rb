require "test_helper"

class PassageThreadsControllerTest < ActionDispatch::IntegrationTest
  setup do
    load_isaiah
    @focus = users(:one).foci.start!(title: "Holy")
    sign_in_as users(:one)
  end

  def other_chapter(number) = Unit.joins(section: :work).find_by!(works: { slug: "isaiah-kjv" }, sections: { number: 41 }, number:)
  def json = response.parsed_body
  def started(*numbers, note: nil)
    PassageThread.start!(@focus, verse(numbers.first)).tap do |t|
      numbers.drop(1).each { |n| t.add!(verse(n)) }
      t.create_note!(focus: @focus, content: note) if note
    end
  end

  # --- starting

  test "starting a thread takes the verse you're on and answers with the thread" do
    assert_difference "PassageThread.count", 1 do
      post focus_threads_path(@focus), params: { unit_id: verse(3).id }, as: :json
    end
    assert_response :created
    thread = PassageThread.last
    assert_equal [ verse(3) ], thread.units.to_a
    assert_equal thread.id, json["thread"]["id"]
    assert json["thread"]["open"]
    assert_equal "Isaiah 40:3", json["thread"]["reference"]
    assert_equal [ 3 ], json["thread"]["verses"].map { it["number"] }
    assert_nil json["thread"]["note"]
  end

  test "the thread says which of its verses have a note of their own under its focus" do
    @focus.notes.create!(unit: verse(5), content: "Five's own")
    users(:one).foci.create!(title: "Other").notes.create!(unit: verse(3), content: "Elsewhere")
    thread = started(3)
    post focus_thread_units_path(@focus, thread), params: { unit_id: verse(5).id }, as: :json
    assert_equal [ false, true ], json["thread"]["verses"].map { it["noted"] }
  end

  test "starting one closes the open one, if it has a note" do
    first = started(3, note: "x")
    post focus_threads_path(@focus), params: { unit_id: verse(8).id }, as: :json
    assert first.reload.closed?
    assert_equal 1, @focus.passage_threads.open.count
  end

  test "starting one discards the open one with no note" do
    first = started(3)
    post focus_threads_path(@focus), params: { unit_id: verse(8).id }, as: :json
    assert_not PassageThread.exists?(first.id)
  end

  test "starting on a verse that doesn't exist is a 404" do
    post focus_threads_path(@focus), params: { unit_id: 0 }, as: :json
    assert_response :not_found
  end

  test "a concurrent start that loses the race to the unique index is retried" do
    original = PassageThread.method(:start!)
    raised = false
    racing = lambda do |*args|
      next original.call(*args) if raised
      raised = true
      raise ActiveRecord::RecordNotUnique, "race"
    end
    PassageThread.define_singleton_method(:start!, racing)
    begin
      post focus_threads_path(@focus), params: { unit_id: verse(3).id }, as: :json
    ensure
      PassageThread.define_singleton_method(:start!, original)
    end
    assert_response :created
    assert_equal 1, @focus.passage_threads.open.count
  end

  # --- adding and taking out

  test "adding a verse" do
    thread = started(3)
    post focus_thread_units_path(@focus, thread), params: { unit_id: verse(5).id }, as: :json
    assert_response :success
    assert_equal [ 3, 5 ], json["thread"]["verses"].map { it["number"] }
    assert_equal "3, 5", json["thread"]["verses_label"]
  end

  test "a verse of another section is refused" do
    thread = started(3)
    post focus_thread_units_path(@focus, thread), params: { unit_id: other_chapter(1).id }, as: :json
    assert_response :unprocessable_entity
    assert json["error"].present?
    assert_equal [ verse(3) ], thread.reload.units.to_a
  end

  test "a closed thread takes no verses" do
    thread = started(3, note: "x")
    thread.close!
    post focus_thread_units_path(@focus, thread), params: { unit_id: verse(5).id }, as: :json
    assert_response :unprocessable_entity
  end

  test "taking a verse out" do
    thread = started(3, 5)
    delete focus_thread_unit_path(@focus, thread, verse(5)), as: :json
    assert_response :success
    assert_equal [ 3 ], json["thread"]["verses"].map { it["number"] }
  end

  test "taking out the last verse of a thread with no note deletes it" do
    thread = started(3)
    assert_difference "PassageThread.count", -1 do
      delete focus_thread_unit_path(@focus, thread, verse(3)), as: :json
    end
    assert_response :success
    assert_nil json["thread"]
  end

  test "the last verse of a thread with a note can't be taken out" do
    thread = started(3)
    @focus.notes.create!(passage_thread: thread, content: "Together")
    assert_no_difference "PassageThread.count" do
      delete focus_thread_unit_path(@focus, thread, verse(3)), as: :json
    end
    assert_response :unprocessable_entity
    assert_equal [ verse(3) ], thread.reload.units.to_a
  end

  test "a closed thread's verses can't be taken out" do
    thread = started(3, 4, note: "x")
    thread.close!
    delete focus_thread_unit_path(@focus, thread, verse(4)), as: :json
    assert_response :unprocessable_entity
    assert_equal [ 3, 4 ], thread.reload.units.map(&:number)
  end

  test "a verse of another reader's private text is a 404" do
    work = UserText.new(title: "Diary", source: "Private words.").publish!(users(:two))
    unit = work.sections.sole.units.sole
    post focus_threads_path(@focus), params: { unit_id: unit.id }, as: :json
    assert_response :not_found
    thread = started(3)
    post focus_thread_units_path(@focus, thread), params: { unit_id: unit.id }, as: :json
    assert_response :not_found
  end

  test "a missing verse is a 404" do
    post focus_threads_path(@focus), as: :json
    assert_response :not_found
  end

  # --- closing and reopening

  test "closing" do
    thread = started(3, note: "x")
    patch close_focus_thread_path(@focus, thread), as: :json
    assert_response :success
    assert thread.reload.closed?
    assert_not json["thread"]["open"]
  end

  test "closing a thread with no note deletes it" do
    thread = started(3)
    assert_difference "PassageThread.count", -1 do
      patch close_focus_thread_path(@focus, thread), as: :json
    end
    assert_response :success
    assert_nil json["thread"]
  end

  test "closing a closed thread leaves its closing time alone" do
    thread = started(3, note: "x")
    thread.close!
    closed_at = thread.reload.closed_at
    patch close_focus_thread_path(@focus, thread), as: :json
    assert_response :success
    assert_equal closed_at, thread.reload.closed_at
  end

  test "closing a closed thread whose note has been cleared deletes it" do
    thread = started(3, note: "x")
    thread.close!
    thread.note.destroy!
    patch close_focus_thread_path(@focus, thread), as: :json
    assert_response :success
    assert_not PassageThread.exists?(thread.id)
  end

  test "reopening from the notes page (a form, not the reader's script) goes to the reader at the thread's last verse" do
    old = started(3, 4, 6, note: "x")
    old.close!
    patch reopen_focus_thread_path(@focus, old, back: "notes")
    assert_redirected_to reading_path("isaiah-kjv", 40, 6)
    assert old.reload.open?
  end

  test "reopening closes the open one" do
    old = started(3, note: "x")
    old.close!
    current = started(8, note: "y")
    patch reopen_focus_thread_path(@focus, old), as: :json
    assert_response :success
    assert old.reload.open?
    assert current.reload.closed?
  end

  test "reopening with a verse adds it" do
    old = started(3, note: "x")
    old.close!
    patch reopen_focus_thread_path(@focus, old), params: { unit_id: verse(4).id }, as: :json
    assert_response :success
    assert_equal [ 3, 4 ], old.reload.units.map(&:number)
  end

  test "reopening with a verse of another section is refused and changes nothing" do
    old = started(3, note: "x")
    old.close!
    patch reopen_focus_thread_path(@focus, old), params: { unit_id: other_chapter(1).id }, as: :json
    assert_response :unprocessable_entity
    assert old.reload.closed?
  end

  test "a thread of another focus is a 404 through this one" do
    elsewhere = users(:one).foci.start!(title: "Mercy")
    theirs = PassageThread.start!(elsewhere, verse(3))
    patch close_focus_thread_path(@focus, theirs), as: :json
    assert_response :not_found
    assert theirs.reload.open?
  end

  test "a thread works from a focus that isn't current" do
    old = users(:one).foci.start!(title: "Older")
    users(:one).foci.start!(title: "Newest")
    post focus_threads_path(old), params: { unit_id: verse(3).id }, as: :json
    assert_response :created
    assert_equal old, PassageThread.last.focus
  end

  # --- the note

  test "the thread's note is saved to a real Note on the thread, with no number" do
    thread = started(3, 4)
    assert_difference "Note.count", 1 do
      put focus_thread_note_path(@focus, thread), params: { note: { content: "Together." } }, as: :turbo_stream
    end
    assert_response :success
    assert_equal "true", response.headers["X-Noted"]
    note = Note.last
    assert_equal [ thread, @focus, nil, nil ], [ note.passage_thread, note.focus, note.unit, note.number ]
    assert_equal note.id.to_s, response.headers["X-Note-Id"]
    assert_select "turbo-stream[action=update][targets=?]", ".focus-notes-count" do
      assert_select "template", "1"
    end
  end

  test "a save answers with streams only: no second editor for the page to take in" do
    thread = started(3)
    put focus_thread_note_path(@focus, thread), params: { note: { content: "Together." } }, as: :turbo_stream
    assert_select "form", 0
    assert_select "turbo-frame", 0
    assert_select "turbo-stream[action=update][target=?]", "reread_text_note_#{thread.reload.note.id}" do
      assert_select "template", /Together\./
    end
  end

  test "the editor answers in the frame that asks: the notes page's, or the reader's thread tab" do
    thread = started(3)
    get focus_thread_note_path(@focus, thread), headers: { "Turbo-Frame" => "note_editor" }
    assert_select "turbo-frame#note_editor form[action=?]", focus_thread_note_path(@focus, thread)
    get focus_thread_note_path(@focus, thread), headers: { "Turbo-Frame" => "thread_note_editor" }
    assert_select "turbo-frame#thread_note_editor form"
    assert_select "turbo-frame#note_editor", 0
  end

  test "later saves update the same note" do
    thread = started(3)
    put focus_thread_note_path(@focus, thread), params: { note: { content: "one" } }, as: :turbo_stream
    assert_no_difference "Note.count" do
      put focus_thread_note_path(@focus, thread), params: { note: { content: "two" } }, as: :turbo_stream
    end
    assert_equal "two", thread.reload.note.content.to_plain_text
  end

  test "clearing the editor deletes the note and the thread stays" do
    thread = started(3)
    @focus.notes.create!(passage_thread: thread, content: "x")
    assert_difference "Note.count", -1 do
      put focus_thread_note_path(@focus, thread), params: { note: { content: "" } }, as: :turbo_stream
    end
    assert_equal "false", response.headers["X-Noted"]
    assert PassageThread.exists?(thread.id)
  end

  test "a closed thread's note can be written" do
    thread = started(3, note: "x")
    thread.close!
    put focus_thread_note_path(@focus, thread), params: { note: { content: "Still mine." } }, as: :turbo_stream
    assert_response :success
    assert thread.reload.note
  end

  test "the editor shows the note" do
    thread = started(3)
    @focus.notes.create!(passage_thread: thread, content: "Together")
    get focus_thread_note_path(@focus, thread)
    assert_response :success
    assert_select "form[action=?]", focus_thread_note_path(@focus, thread)
  end

  test "the note saves to the thread's own focus, whichever is current" do
    old = users(:one).foci.start!(title: "Older")
    users(:one).foci.start!(title: "Newest")
    thread = PassageThread.start!(old, verse(3))
    put focus_thread_note_path(old, thread), params: { note: { content: "Under the older one." } }, as: :turbo_stream
    assert_response :success
    assert_equal old, thread.reload.note.focus
  end

  test "the thread's answer says how long it has left without a note, by the server's clock" do
    freeze_time
    post focus_threads_path(@focus), params: { unit_id: verse(3).id }, as: :json
    assert_equal PassageThread::STALE_AFTER.in_milliseconds, json["thread"]["lasts_ms"]
  end

  test "note text is kept out of the logs" do
    thread = started(3)
    put focus_thread_note_path(@focus, thread), params: { note: { content: "Private thought." } }, as: :turbo_stream
    assert_equal "[FILTERED]", request.filtered_parameters.dig("note", "content")
  end
end
