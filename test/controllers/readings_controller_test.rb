require "test_helper"

class ReadingsControllerTest < ActionDispatch::IntegrationTest
  setup do
    load_isaiah
    @focus = users(:one).foci.start!(title: "What does it mean to be holy?")
    sign_in_as users(:one)
  end

  test "defaults to the first verse" do
    get reading_path("isaiah-kjv", 40)
    assert_response :success
    assert_select ".now .ref", "Isaiah 40:1"
    assert_select ".step-of", "1 of 31"
    assert_select ".unit-grid .cell", 31
    assert_select ".cell.current", "1"
  end

  test "the URL selects the verse, and the arrows name the verses either side" do
    get reading_path("isaiah-kjv", 40, 25)
    assert_select ".now", /To whom then will ye liken me/
    assert_select ".now", text: /Have ye not known/, count: 0
    assert_select ".step-of", "25 of 31"
    assert_select "button.step[title=?]", "Verse 24"
    assert_select "button.step[title=?]", "Verse 26"
    assert_select ".cell.current", "25"
  end

  test "at a chapter's edge the arrows name the neighboring chapter" do
    get reading_path("isaiah-kjv", 40, 1)
    assert_select "button.step[title=?]", "Isaiah 39"
    get reading_path("isaiah-kjv", 40, 31)
    assert_select "button.step[title=?]", "Isaiah 41"
  end

  test "the phone sheet's handle shows the start of the note, or invites one" do
    get reading_path("isaiah-kjv", 40, 25)
    assert_select ".panel-handle .handle-unit .preview.empty", "Write a note"

    @focus.notes.create!(unit: verse(25), content: "<p>The holy as the <em>incomparable</em>.</p>")
    get reading_path("isaiah-kjv", 40, 25)
    assert_select ".panel-handle .handle-unit .preview:not(.empty)", "The holy as the incomparable."
  end

  test "the note sheet's focus tab lists the notes on the whole focus, newest first, under a slip for a new one" do
    get reading_path("isaiah-kjv", 40, 25)
    assert_select "#sheet_tab_focus .tab-count", ""
    assert_select "#sheet_pane_focus .fs-new", /New note/
    assert_select "#sheet_pane_focus .fs-empty", /Focus 1, Focus 2/
    assert_select ".handle-focus .preview", "No notes on the focus yet"
    assert_select "#sheet_pane_focus template .fs-num", "Focus 1"

    @focus.notes.create!(unit: verse(3), content: "On a passage")
    first = @focus.notes.create!(content: "Holiness keeps arriving as comparison", created_at: 2.days.ago)
    second = @focus.notes.create!(content: "<p>Off the scale entirely</p>")
    get reading_path("isaiah-kjv", 40, 25)
    assert_select "#sheet_tab_focus .tab-count", "(2)"
    assert_select "#sheet_pane_focus .fs-notes .fs-note", 2
    assert_select "#sheet_pane_focus .fs-notes .fs-note:first-child[data-editor-url=?] .fs-num", focus_note_path(@focus, second), "Focus 2"
    assert_select "#sheet_pane_focus .fs-notes .fs-note:last-child[data-editor-url=?] .fs-num", focus_note_path(@focus, first), "Focus 1"
    assert_select "##{ActionView::RecordIdentifier.dom_id(second, :focus_sheet_text)}", "Off the scale entirely"
    assert_select "#sheet_pane_focus template .fs-num", "Focus 3"
    assert_select ".handle-focus .preview", "2 notes on the whole focus"
    assert_select "#focus_sheet_all[href=?]", focus_notes_path(@focus), text: "All 3 notes on this focus →"
    assert_select "#sheet_pane_focus lexxy-editor", 0 # nothing open until asked
  end

  test "Random rolls in the innermost collection, with the wider scopes behind a disclosure" do
    get reading_path("isaiah-kjv", 40)
    assert_select ".menu-row a.menu-item[href=?]", random_collection_path("old-testament"), text: /Old Testament/
    assert_select ".menu-sub a.menu-item[href=?]", random_work_path("isaiah-kjv")
    assert_select ".menu-sub a.menu-item[href=?]", random_path
    assert_select "#rail-random .menu-item" do |items|
      assert_equal [ "Old Testament", "Isaiah", "Bible", "Sacred Texts", "Whole library" ], items.map { it.text.strip }
    end
    assert_select ".rail-random .rail-dest", "in Old Testament"
  end

  test "unknown verse is a 404" do
    get reading_path("isaiah-kjv", 40, 99)
    assert_response :not_found
  end

  test "marks the language, the current verse and the live region for assistive tech" do
    get reading_path("isaiah-kjv", 40, 25)
    assert_select "html[lang=en]"
    assert_select ".cell[aria-current=true]", 1
    assert_select ".cell[aria-current=true]", "25"
    assert_select ".now[aria-live=polite]"
    assert_select ".panel-handle[aria-expanded=false]"
  end

  test "the reading page has an autosaving note editor for the current verse" do
    get reading_path("isaiah-kjv", 40, 25)
    assert_select "turbo-frame#note_editor form[action=?]", unit_note_path(verse(25))
  end

  test "the page title names the chapter" do
    get reading_path("isaiah-kjv", 40, 25)
    assert_select "title", "Isaiah 40 · Study Carrel"
  end

  test "the rail's Go up shows the library down to the chapter, with the chapters either side" do
    get reading_path("isaiah-kjv", 40, 25)
    assert_select ".page-trail", 0
    assert_select ".rail button[aria-controls=rail-up]", text: "Go up"
    labels = css_select("#rail-up .trail li").map { |i| i.text.strip }
    assert_equal "Library", labels.first
    assert_equal "Isaiah 40", labels.last
    assert_includes labels, "Old Testament"
    assert_equal 1, labels.count { |t| t.start_with?("Isaiah") }
    assert_select "#rail-up .trail li:last-child a[aria-current=page]", "Isaiah 40"
    assert_select "#rail-up .trail-sides a[href=?]", reading_path("isaiah-kjv", 39), text: /Isaiah 39/
    assert_select "#rail-up .trail-sides a[href=?]", reading_path("isaiah-kjv", 41), text: /Isaiah 41/
  end

  test "the rail has your focuses, recent places, search, random, kept and the account, but not continue reading" do
    get reading_path("isaiah-kjv", 40, 25)
    assert_select ".rail a.rail-btn[href=?]", foci_path, text: "Your focuses"
    assert_select ".rail .history-btn[aria-label=?]", "Recent places"
    assert_select ".rail a.rail-btn[href=?]", search_path(work: "isaiah-kjv"), text: /in Isaiah/
    assert_select ".rail a.rail-btn[href=?]", kept_path
    assert_select ".rail a.rail-btn[href=?]", focus_notes_path(@focus)
    assert_select ".rail #rail-random"
    assert_select ".rail #rail-me button.menu-item", "Light / dark"
    assert_select ".rail #rail-me form[action=?]", session_path
    assert_select ".rail #nav-menu a.menu-item[href=?]", foci_path # the ⋯, for phones
    assert_select ".rail a[href=?]", continue_path, count: 0
    assert_select ".rail a.rail-btn[href=?]", library_path, count: 0
  end

  test "requires sign in" do
    delete session_path
    get reading_path("isaiah-kjv", 40)
    assert_redirected_to new_session_path
  end

  def threads_data = JSON.parse(css_select("script[data-threads]").first.text)
  def chapter41(number) = Unit.joins(section: :work).find_by!(works: { slug: "isaiah-kjv" }, sections: { number: 41 }, number:)

  test "the page carries the section's threads for the reader's script" do
    open = PassageThread.start!(@focus, verse(3))
    open.add!(verse(4))
    open.add!(verse(8))
    @focus.notes.create!(passage_thread: open, content: "These make one point about comfort.")
    closed = PassageThread.start!(@focus, verse(20))
    @focus.notes.create!(passage_thread: closed, content: "Twenty.")
    elsewhere = PassageThread.start!(@focus, chapter41(1))
    @focus.notes.create!(passage_thread: elsewhere, content: "Elsewhere.")
    open.reload.reopen!

    get reading_path("isaiah-kjv", 40, 3)
    data = threads_data
    assert_equal [ open.id, closed.id ].sort, data["threads"].map { it["id"] }.sort
    mine = data["threads"].find { it["id"] == open.id }
    assert mine["open"]
    assert_equal [ 3, 4, 8 ], mine["verses"].map { it["number"] }
    assert_equal "3–4, 8", mine["verses_label"]
    assert_equal "Isaiah 40:3–4, 8", mine["reference"]
    assert_equal "These make one point about comfort.", mine["note"]
    assert_equal open.id, data["open"]["id"]
    assert_not data["threads"].find { it["id"] == closed.id }["open"]
  end

  test "the open thread comes along on a verse of another section, but isn't in its threads" do
    open = PassageThread.start!(@focus, verse(3))
    get reading_path("isaiah-kjv", 41, 1)
    data = threads_data
    assert_equal [], data["threads"]
    assert_equal open.id, data["open"]["id"]
    assert_equal "Isaiah 40:3", data["open"]["reference"]
    assert_equal verse(3).body.truncate(160), data["open"]["verses"].first["text"]
  end

  test "no threads, no open thread" do
    get reading_path("isaiah-kjv", 40, 3)
    assert_equal({ "threads" => [], "open" => nil }, threads_data)
  end

  test "a thread with no note left untouched too long isn't carried, swept or not" do
    PassageThread.start!(@focus, verse(3))
    travel 13.hours
    sign_in_as users(:one)
    get reading_path("isaiah-kjv", 40, 3)
    assert_equal({ "threads" => [], "open" => nil }, threads_data)
  end

  test "a thread's note doesn't become the verse's note in the page" do
    thread = PassageThread.start!(@focus, verse(3))
    @focus.notes.create!(passage_thread: thread, content: "Thread only.")
    get reading_path("isaiah-kjv", 40, 3)
    assert_select ".cell.has", 0
    assert_no_match "Thread only.", css_select("trix-editor, lexxy-editor, textarea").to_s
  end
end
