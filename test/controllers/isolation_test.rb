require "test_helper"

# Readers share the library but nothing else: one user's foci, notes and position are invisible
# (and untouchable) to another, admins included.
class IsolationTest < ActionDispatch::IntegrationTest
  setup do
    load_isaiah
    @owner, @other = users(:one), users(:two)
    @owner_focus = @owner.foci.start!(title: "Owner's focus")
    @owner_note = @owner_focus.notes.create!(unit: verse(3), content: "Owner's private thought")
    @owner.update!(admin: true)
  end

  test "a new reader starts with no focus, not the owner's" do
    sign_in_as @other
    get root_path
    follow_redirect!
    assert_redirected_to new_focus_path
    get reading_path("isaiah-kjv", 40, 3)
    assert_redirected_to new_focus_path
  end

  test "each reader has their own current focus; starting one doesn't touch the other's" do
    sign_in_as @other
    post foci_path, params: { focus: { title: "Other's focus" } }
    assert_equal "Other's focus", @other.foci.current_one.title
    assert_equal "Owner's focus", @owner.foci.current_one.title
  end

  test "notes, exports and the foci list show only the reader's own" do
    @other.foci.start!(title: "Other's focus")
    sign_in_as @other

    get "/notes"
    follow_redirect!
    assert_no_match "Owner's private thought", response.body
    get export_focus_notes_path(@other.foci.current_one)
    assert_no_match "Owner's private thought", response.body
    assert_no_match "Owner's focus", response.body
    get focus_notes_path(@owner_focus)
    assert_response :not_found
    get export_focus_notes_path(@owner_focus)
    assert_response :not_found
    get foci_path
    assert_no_match "Owner's focus", response.body
    get reading_path("isaiah-kjv", 40, 3)
    assert_no_match "Owner's private thought", response.body
  end

  test "another reader's note on the same verse can't be shown, changed or deleted" do
    @other.foci.start!(title: "Other's focus")
    sign_in_as @other

    get unit_note_path(@owner_note.unit)
    assert_no_match "Owner's private thought", response.body
    assert_no_difference -> { Note.count } do
      put unit_note_path(@owner_note.unit), params: { note: { content: "" } }, as: :turbo_stream
    end
    put unit_note_path(@owner_note.unit), params: { note: { content: "Mine" } }, as: :turbo_stream
    assert_match "Owner's private thought", @owner_note.reload.content.to_plain_text
  end

  test "another reader's focus can't be noted under from the reader, or listed to" do
    @other.foci.start!(title: "Other's focus")
    sign_in_as @other
    get focus_unit_note_path(@owner_focus, verse(3))
    assert_response :not_found
    assert_no_difference -> { Note.count } do
      put focus_unit_note_path(@owner_focus, verse(3)), params: { note: { content: "" } }, as: :turbo_stream
    end
    assert_response :not_found
    get unit_foci_path(verse(3))
    assert_no_match "Owner's focus", response.body
    get unit_note_path(verse(3))
    assert_no_match "Owner's focus", response.body
  end

  test "another reader's focus can't be edited, made current, archived or unarchived" do
    sign_in_as @other
    get edit_focus_path(@owner_focus)
    assert_response :not_found
    patch focus_path(@owner_focus), params: { focus: { title: "Hijacked" } }
    assert_response :not_found
    patch make_current_focus_path(@owner_focus)
    assert_response :not_found
    patch make_current_focus_path(@owner_focus, back: "reader", unit_id: verse(3).id)
    assert_response :not_found
    patch archive_focus_path(@owner_focus)
    assert_response :not_found
    assert_not @owner_focus.reload.archived?
    @owner_focus.archive!
    patch unarchive_focus_path(@owner_focus)
    assert_response :not_found
    assert @owner_focus.reload.archived?
    get archived_foci_path
    assert_no_match "Owner's focus", response.body
    assert_equal "Owner's focus", @owner_focus.reload.title
  end

  test "another reader's threads can't be started, changed, closed or noted" do
    thread = PassageThread.start!(@owner_focus, verse(3))
    @owner_focus.notes.create!(passage_thread: thread, content: "Owner's thread note")
    @other.foci.start!(title: "Other's focus")
    sign_in_as @other

    post focus_threads_path(@owner_focus), params: { unit_id: verse(8).id }, as: :json
    assert_response :not_found
    post focus_thread_units_path(@owner_focus, thread), params: { unit_id: verse(8).id }, as: :json
    assert_response :not_found
    delete focus_thread_unit_path(@owner_focus, thread, verse(3)), as: :json
    assert_response :not_found
    patch close_focus_thread_path(@owner_focus, thread), as: :json
    assert_response :not_found
    patch reopen_focus_thread_path(@owner_focus, thread), as: :json
    assert_response :not_found
    get focus_thread_note_path(@owner_focus, thread)
    assert_response :not_found
    put focus_thread_note_path(@owner_focus, thread), params: { note: { content: "" } }, as: :turbo_stream
    assert_response :not_found

    assert thread.reload.open?
    assert_equal [ verse(3) ], thread.units.to_a
    assert_equal "Owner's thread note", thread.note.content.to_plain_text
  end

  test "another reader's thread doesn't show in the reader's page" do
    thread = PassageThread.start!(@owner_focus, verse(3))
    @other.foci.start!(title: "Other's focus")
    sign_in_as @other
    get reading_path("isaiah-kjv", 40, 3)
    assert_response :success
    assert_equal [], JSON.parse(css_select("script[data-threads]").first.text)["threads"]
    assert_nil JSON.parse(css_select("script[data-threads]").first.text)["open"]
  end

  test "saving a position moves only the reader's own focus" do
    other_focus = @other.foci.start!(title: "Other's focus")
    sign_in_as @other
    patch position_path, params: { unit_id: verse(5).id }
    assert_equal verse(5), other_focus.reload.last_unit
    assert_nil @owner_focus.reload.last_unit
  end

  test "the work page marks only the reader's own notes" do
    @other.foci.start!(title: "Other's focus")
    sign_in_as @other
    get work_path("isaiah-kjv")
    assert_select "nav.chapters a.tick.has", 0

    sign_in_as @owner
    get work_path("isaiah-kjv")
    assert_select "nav.chapters a.tick.has", 1
  end

  test "an admin can't read other readers' notes either" do
    assert @owner.admin?
    @other.foci.start!(title: "Other's focus")
    @other.foci.current_one.notes.create!(unit: verse(2), content: "Other's private thought")
    sign_in_as @owner

    get focus_notes_path(@other.foci.current_one)
    assert_response :not_found
    get export_focus_notes_path(@other.foci.current_one)
    assert_response :not_found
  end

  test "a reader's own text is invisible to everyone else: not listed, read, searched, rolled, noted, kept or deleted" do
    work = UserText.new(title: "Diary", source: "Private words about porcupines.").publish!(@owner)
    unit = work.sections.sole.units.sole
    other_focus = @other.foci.start!(title: "Other's focus")
    sign_in_as @other

    get library_path
    assert_no_match "Diary", response.body
    get texts_path
    assert_no_match "Diary", response.body
    get work_path(work)
    assert_response :not_found
    get reading_path(work.slug, 1, 1)
    assert_response :not_found
    get search_path(q: "porcupines")
    assert_no_match "Private words", response.body
    get search_path(q: "porcupines", work: work.slug)
    assert_response :not_found
    get random_work_path(work.slug)
    assert_response :not_found
    20.times { get random_path; assert_no_match work.slug, response.location.to_s }
    get unit_note_path(unit)
    assert_response :not_found
    put unit_note_path(unit), params: { note: { content: "Mine" } }, as: :turbo_stream
    assert_response :not_found
    post unit_keep_path(unit), as: :json
    assert_response :not_found
    patch position_path, params: { unit_id: unit.id }
    assert_response :not_found
    delete text_path(work)
    assert_response :not_found

    assert Work.exists?(work.id)
    assert_empty Note.where(unit:)
    assert_empty Keep.where(unit:)
    assert_nil other_focus.reload.last_unit
  end

  test "a reader's own collection is invisible to everyone else: not listed, opened, searched, rolled, shelved, added to or deleted" do
    pearl = @owner.collections.create!(name: "Owner's pearl")
    work = UserText.new(title: "Moses", source: "Private words about porcupines.", collection_id: pearl.id).publish!(@owner)
    mine = @other.shelves.create!(name: "Mine")
    @other.foci.start!(title: "Other's focus")
    sign_in_as @other

    [ library_path, texts_path, new_text_path(collection: pearl.slug), new_shelf_path ].each do |path|
      get path
      assert_no_match "Owner's pearl", response.body, path
    end
    [ collection_path(pearl), delete_collection_path(pearl), random_collection_path(pearl.slug), search_path(q: "porcupines", collection: pearl.slug) ].each do |path|
      get path
      assert_response :not_found, path
    end
    delete collection_path(pearl)
    assert_response :not_found
    post shelf_item_path(mine, key: "collection-#{pearl.id}")
    assert_response :not_found
    post shelves_path, params: { shelf: { name: "Sneaky" }, items: [ "collection-#{pearl.id}" ] }
    assert_empty @other.shelves.find_by!(name: "Sneaky").items
    assert_no_difference -> { Work.count } do
      post texts_path, params: { user_text: { title: "Cuckoo", source: "Words.", collection_id: pearl.id } }
    end
    assert_response :not_found

    assert_equal [ work ], pearl.reload.works.to_a
  end

  test "another reader's shelf can't be seen, rolled in, searched, changed or added to" do
    shelf = @owner.shelves.create!(name: "Owner's shelf")
    shelf.replace!([ verse(3).section.work ])
    sign_in_as @other

    get library_path
    assert_no_match "Owner's shelf", response.body
    get work_path("isaiah-kjv")
    assert_no_match "Owner's shelf", response.body
    [ shelf_path(shelf), edit_shelf_path(shelf), random_shelf_path(shelf), search_path(q: "comfort", shelf: shelf.slug) ].each do |path|
      get path
      assert_response :not_found, path
    end
    patch shelf_path(shelf), params: { shelf: { name: "Hijacked" }, items: [ "" ] }
    assert_response :not_found
    delete shelf_path(shelf)
    assert_response :not_found
    post shelf_item_path(shelf, key: "work-#{verse(3).section.work.id}")
    assert_response :not_found
    assert_equal "Owner's shelf", shelf.reload.name
    assert_equal 1, shelf.items.count
  end

  test "another reader's text can't be put on a shelf" do
    diary = UserText.new(title: "Owner's diary", source: "Private words.").publish!(@owner)
    mine = @other.shelves.create!(name: "Mine")
    sign_in_as @other

    post shelf_item_path(mine, key: "work-#{diary.id}")
    assert_response :not_found
    post shelves_path, params: { shelf: { name: "Sneaky" }, items: [ "work-#{diary.id}" ] }
    assert_empty @other.shelves.find_by!(name: "Sneaky").items
    get new_shelf_path
    assert_no_match "Owner's diary", response.body
  end

  test "another reader's reread, scratchpad, labels and position can't be seen, changed or used" do
    label = @owner_note.label!("Owner's label")
    @owner_focus.update!(scratchpad: "Owner's scratch")
    mine = @other.foci.start!(title: "Other's focus")
    my_note = mine.notes.create!(unit: verse(4), content: "Mine")
    sign_in_as @other

    get focus_reread_path(@owner_focus)
    assert_response :not_found
    get focus_notes_path(@owner_focus)
    assert_response :not_found
    get focus_notes_path(mine, label: label.id)
    assert_response :not_found
    put focus_scratchpad_path(@owner_focus), params: { scratchpad: { content: "Hijacked" } }, as: :json
    assert_response :not_found
    post focus_note_labels_path(@owner_focus, @owner_note), params: { name: "Hijacked" }, as: :turbo_stream
    assert_response :not_found
    delete focus_note_label_path(@owner_focus, @owner_note, label), as: :turbo_stream
    assert_response :not_found
    delete focus_note_label_path(mine, my_note, label), as: :turbo_stream
    assert_response :not_found

    post focus_note_labels_path(mine, my_note), params: { name: "Owner's label" }, as: :turbo_stream
    assert_not_equal label, my_note.labels.sole, "a label of the same name is the reader's own"
    get focus_notes_path(mine)
    assert_no_match "Owner's scratch", response.body
    assert_equal [ label ], @owner_note.labels.reload
    assert_equal "Owner's scratch", @owner_focus.reload.scratchpad.to_plain_text
  end
end
