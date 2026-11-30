require "application_system_test_case"

class ThreadsTest < ApplicationSystemTestCase
  setup do
    load_isaiah
    @focus = users(:one).foci.start!(title: "Holy")
    sign_in_as users(:one)
  end

  # The sheet's tab is remembered for the sitting.
  teardown { execute_script("try { sessionStorage.clear() } catch {}") }

  def keys(*keys) = page.driver.browser.action.send_keys(*keys).perform

  def thread_on(*numbers, note: nil)
    PassageThread.start!(@focus, verse(numbers.first)).tap do |thread|
      numbers.drop(1).each { thread.add!(verse(it)) }
      note_on thread, note if note
    end
  end

  test "start a thread on a verse, read the next one apart from it, and add it" do
    visit reading_path("isaiah-kjv", 40, 10)
    assert_no_selector ".thread-pill"
    click_on "Thread"

    assert_selector ".thread-pill .thread-label", text: "10"
    assert_selector ".thread-pill .thread-tog.in", text: "✓ 10"
    assert_selector ".now-head .in-thread", text: "the thread starts here"
    assert_equal 1, PassageThread.open.count
    assert_equal [ verse(10) ], @focus.passage_threads.open.first.units.to_a

    find(".step[title='Verse 11']").click
    # the verse you're on stands alone, the thread previewed over the focus
    assert_selector ".tpreview", text: /thread · 10/i
    assert_selector ".tpreview .tp-line", count: 1
    assert_no_selector ".agg .tv2"
    assert_selector ".thread-tog", text: "+ 11"

    find(".thread-tog").click
    assert_selector ".agg .tv2", count: 2
    assert_selector ".agg .tv2.cur", text: /11/
    assert_selector ".thread-label", text: "10–11"
    assert_no_selector ".tpreview .tp-line"
    assert_selector ".now-head .in-thread", text: "in the thread · 10–11"
    assert_equal [ 10, 11 ], @focus.passage_threads.open.first.units.map(&:number)
  end

  test "a thread with gaps reads together with what's left out marked, and a tap goes to another verse" do
    thread_on 10, 11, 13
    visit reading_path("isaiah-kjv", 40, 11)
    assert_selector ".agg .tv2", count: 3
    assert_selector ".agg .gap2", text: "12 left out"
    assert_selector ".agg .tv2.cur .vn", text: "11"
    assert_selector ".thread-tog", text: "✓ 11"

    find(".agg .tv2:not(.cur)", text: "13").click
    assert_selector ".step-of", text: "13 of"
    assert_selector ".agg .tv2.cur .vn", text: "13"
    assert_current_path reading_path("isaiah-kjv", 40, 13)
  end

  test "the verses you're not on run together, their numbers in the text, the one you're on apart" do
    thread_on 10, 11, 12, 14
    visit reading_path("isaiah-kjv", 40, 12)
    assert_flows [ %w[10 11], %w[14] ]
    assert_selector ".agg > .tv2.cur .vn", text: "12"
    assert_numbers_in_the_text

    find(".agg .tv2:not(.cur) .vn", text: "10").click
    assert_selector ".step-of", text: "10 of"
    assert_flows [ %w[11 12], %w[14] ]
    assert_selector ".agg > .tv2.cur .vn", text: "10"

    find(".step[title='Verse 11']").click
    find(".step[title='Verse 12']").click
    find(".step[title='Verse 13']").click
    find(".thread-tog", text: "+ 13").click
    assert_flows [ %w[10 11 12], %w[14] ]

    page.driver.browser.manage.window.resize_to(390, 800)
    assert_numbers_in_the_text
  ensure
    page.driver.browser.manage.window.resize_to(1400, 1000)
  end

  test "taking the verse you're on out puts the thread back over the focus" do
    thread_on 10, 11
    visit reading_path("isaiah-kjv", 40, 11)
    assert_selector ".agg .tv2", count: 2

    find(".thread-tog").click
    assert_no_selector ".agg .tv2"
    assert_selector ".tpreview .tp-line", count: 1
    assert_selector ".thread-tog", text: "+ 11"
    assert_equal [ 10 ], @focus.passage_threads.open.first.units.map(&:number)
  end

  test "t starts a thread, adds and takes out the verse you're on; c closes it" do
    visit reading_path("isaiah-kjv", 40, 10)
    keys "t"
    assert_selector ".thread-pill .thread-tog.in", text: "✓ 10"
    keys :arrow_right
    assert_selector ".step-of", text: "11 of"
    keys "t"
    assert_selector ".agg .tv2", count: 2
    keys "t"
    assert_no_selector ".agg .tv2"
    assert_selector ".thread-tog", text: "+ 11"

    keys "c" # no note: it's discarded
    assert_selector ".thread-start", text: "Thread"
    assert_no_selector ".agg .tv2"
    assert_equal 0, PassageThread.count
  end

  test "closing a thread keeps it read together on its verses, with Reopen on the pill" do
    thread = thread_on 10, 11, note: "Twice."
    visit reading_path("isaiah-kjv", 40, 10)
    find(".thread-shut").click

    assert_selector ".thread-pill.closed .thread-reopen", text: "Reopen"
    assert_selector ".agg .tv2", count: 2 # still read together
    assert_selector ".now-head .in-thread.was", text: "a thread · 10–11"
    assert_predicate thread.reload, :closed?

    find(".thread-reopen").click
    assert_selector ".thread-pill:not(.closed) .thread-tog.in", text: "✓ 10"
    assert_selector ".now-head .in-thread:not(.was)", text: "in the thread · 10–11"
    assert_predicate thread.reload, :open?
  end

  test "t on a closed thread's verse reopens it" do
    thread = thread_on 10, 11, note: "Twice."
    thread.close!
    visit reading_path("isaiah-kjv", 40, 11)
    assert_selector ".thread-pill.closed"
    keys "t"
    assert_selector ".thread-pill:not(.closed) .thread-tog.in", text: "✓ 11"
    assert_predicate thread.reload, :open?
  end

  test "on a verse no thread holds, Thread offers the threads closed in this chapter, or a new one" do
    old = thread_on 10, 11, note: "Twice."
    old.update!(closed_at: 2.days.ago)
    newer = thread_on 13, note: "Once."
    newer.close!
    visit reading_path("isaiah-kjv", 40, 20)

    click_on "Thread"
    within ".thread-offer" do
      assert_text "Add 20 to a thread you've closed?"
      picks = all(".pick").map(&:text)
      assert_equal 2, picks.size
      assert_match(/13/, picks.first) # newest first
      assert_match(/10–11/, picks.last)
      assert_no_text "20 left out"
    end
    assert_equal 0, PassageThread.open.count # nothing happens until one is chosen

    click_on "Cancel"
    assert_no_selector ".thread-offer"

    click_on "Thread"
    find(".pick", text: "10–11").click
    assert_selector ".thread-pill .thread-label", text: "10–11, 20"
    assert_selector ".agg .tv2", count: 3
    assert_equal [ 10, 11, 20 ], old.reload.units.map(&:number)
    assert_predicate old, :open?
  end

  test "the offer's New thread starts one on the verse, leaving the closed ones closed" do
    old = thread_on 10, 11, note: "Twice."
    old.close!
    visit reading_path("isaiah-kjv", 40, 20)
    click_on "Thread"
    click_on "New thread with 20"
    assert_selector ".thread-pill .thread-label", text: "20"
    assert_equal [ 20 ], PassageThread.open.first.units.map(&:number)
    assert_predicate old.reload, :closed?
  end

  test "a verse in another closed thread, with one open, offers Reopen by the reference" do
    closed = thread_on 10, 11, note: "Twice."
    closed.close!
    open = thread_on 13, note: "Once."
    visit reading_path("isaiah-kjv", 40, 10)

    assert_selector ".now-head .in-thread.was", text: "a thread · 10–11"
    assert_selector ".agg .tv2", count: 2
    within(".now-head") { click_on "Reopen" }
    assert_selector ".thread-pill .thread-label", text: "10–11"
    assert_predicate closed.reload, :open?
    assert_predicate open.reload, :closed?
  end

  test "reopening another discards the open thread with no note, and says it will" do
    closed = thread_on 10, 11, note: "Twice."
    closed.close!
    bare = thread_on 13
    visit reading_path("isaiah-kjv", 40, 10)
    assert_selector ".now-head button[title='Reopening it discards 13, which has no note']"
    within(".now-head") { click_on "Reopen" }
    assert_selector ".thread-pill .thread-label", text: "10–11"
    assert_not PassageThread.exists?(bare.id)

    visit reading_path("isaiah-kjv", 40, 13)
    assert_selector ".thread-tog", text: "+ 13"
    assert_no_selector ".now-head .in-thread"
  end

  test "an open thread from another chapter shows on the pill and can be discarded, but offers no add" do
    thread_on 10
    visit reading_path("isaiah-kjv", 41, 1)
    assert_selector ".thread-pill .thread-label", text: "10"
    assert_no_selector ".thread-tog"
    assert_selector ".tpreview", text: /thread · isaiah 40:10\s+· in another chapter/i
    click_on "Discard"
    assert_selector ".thread-start"
    assert_equal 0, PassageThread.count
  end

  # --- a thread lasts only with a note

  test "the pill and the tab say Discard until there's a note, and again once it's cleared" do
    thread = thread_on 10, 11
    visit reading_path("isaiah-kjv", 40, 10)
    assert_selector ".thread-shut[title^='Discard']", text: "Discard"
    click_on "sheet_tab_thread"
    assert_selector "#sheet_pane_thread button", text: "Discard the thread"
    assert_selector "#sheet_pane_thread", text: "A thread is kept only with a note."

    editor.send_keys "Kept now."
    assert_selector ".thread-shut[title^='Close']", text: "Close"
    assert_selector "#sheet_pane_thread button", text: "Close the thread"
    assert_selector "#sheet_pane_thread", text: "Saved"

    editor.send_keys [ :control, "a" ], :backspace
    assert_selector ".thread-shut", text: "Discard"
    assert_selector "#sheet_pane_thread", text: "Saved"
    within("#sheet_pane_thread") { click_on "Discard the thread" }
    assert_selector ".thread-start"
    assert_no_selector "#sheet_tab_thread"
    assert_not PassageThread.exists?(thread.id)
  end

  test "a closed thread whose note is cleared can be discarded from its tab" do
    thread = thread_on 10, 11, note: "Soon gone."
    thread.close!
    visit reading_path("isaiah-kjv", 40, 10)
    click_on "sheet_tab_thread"
    assert_selector "#sheet_pane_thread lexxy-editor", text: "Soon gone."
    editor.click
    editor.send_keys [ :control, "a" ], :backspace
    assert_selector "#sheet_pane_thread", text: "With no note, it will be dropped. Write one to keep it."
    assert_selector "#sheet_pane_thread", text: "Saved"
    within("#sheet_pane_thread") { click_on "Discard the thread" }
    assert_selector ".thread-start"
    assert_no_selector ".agg .tv2"
    assert_not PassageThread.exists?(thread.id)
  end

  test "a page left open lets go of a thread with no note once it's gone stale" do
    thread_on 10, 11
    visit reading_path("isaiah-kjv", 40, 10)
    assert_selector ".agg .tv2", count: 2
    later 11
    assert_selector ".thread-pill"
    later 13
    assert_selector ".thread-start"
    assert_no_selector ".agg .tv2"
    assert_no_selector "#sheet_tab_thread"
  end

  test "a page left open keeps a thread with a note" do
    thread_on 10, 11, note: "Twice."
    visit reading_path("isaiah-kjv", 40, 10)
    later 48
    assert_selector ".thread-pill .thread-label", text: "10–11"
  end

  test "a change to a thread that has been swept lets go of it" do
    thread = thread_on 10
    visit reading_path("isaiah-kjv", 40, 11)
    thread.destroy!
    find(".thread-tog").click
    assert_selector ".thread-start"
    assert_no_selector ".tpreview .tp-line"
  end

  test "on phones a thread with no note is discarded with a ✕" do
    thread_on 10
    page.driver.browser.manage.window.resize_to(390, 800)
    visit reading_path("isaiah-kjv", 40, 10)
    assert_selector ".thread-shut[aria-label='Discard the thread']", text: "✕"
    assert_no_selector ".thread-shut", text: "Discard"
    find(".thread-shut").click
    assert_selector ".thread-start"
    assert_equal 0, PassageThread.count
  ensure
    page.driver.browser.manage.window.resize_to(1400, 1000)
  end

  test "a first note still saving from the last page isn't discarded from the next" do
    thread = thread_on 10
    visit reading_path("isaiah-kjv", 40, 10)
    click_on "sheet_tab_thread"
    tamper "PUT", "/note", delayed(2000)
    editor.send_keys "On its way."
    next_chapter
    find(".thread-shut").click
    assert_selector ".thread-pill.closed, .thread-start", wait: 6
    assert_eventually { thread_kept?(thread) && thread.reload.closed? }
    assert_equal "On its way.", thread.note.content.to_plain_text.strip
  end

  test "a note that failed to save isn't discarded with its thread; its tab brings it back" do
    thread = thread_on 10
    visit reading_path("isaiah-kjv", 40, 10)
    click_on "sheet_tab_thread"
    tamper "PUT", "/note", "Promise.resolve(new Response('', { status: 500 }))"
    editor.send_keys "Not lost."
    assert_selector "#sheet_pane_thread", text: "Couldn't save"
    click_on "sheet_tab_unit"
    execute_script "window.fetch = window.realFetch"
    next_chapter
    assert_selector "#sheet_tab_unit[aria-selected=true]"
    find(".thread-shut").click
    assert_eventually { thread_kept?(thread) }
    assert_equal "Not lost.", thread.reload.note.content.to_plain_text.strip
  end

  test "typing into a thread that has gone says so, and the next press lets go of it" do
    thread = thread_on 10
    visit reading_path("isaiah-kjv", 40, 10)
    click_on "sheet_tab_thread"
    assert_selector "#sheet_pane_thread lexxy-editor"
    thread.destroy!
    editor.send_keys "Too late."
    assert_selector "#sheet_pane_thread", text: "Not saved: this thread has gone. Copy your words to keep them."
    assert_selector "#sheet_pane_thread lexxy-editor", text: "Too late."
    find(".thread-shut").click
    assert_selector ".thread-start"
    assert_no_selector "#sheet_tab_thread"
  end

  test "another chapter shows its threads as the server has them, not as the last page did" do
    open = thread_on 10
    visit reading_path("isaiah-kjv", 40, 10)
    assert_selector ".thread-pill"
    open.destroy!
    there = PassageThread.start!(@focus, Unit.joins(section: :work).find_by!(works: { slug: "isaiah-kjv" }, sections: { number: 41 }, number: 1))
    note_on there, "Over here."
    there.close!
    next_chapter
    assert_selector ".thread-pill.closed .thread-reopen"
    assert_no_selector ".thread-tog"
  end

  # By Turbo, as the reader's own links go, so the page's script carries on.
  def next_chapter
    execute_script "Turbo.visit(arguments[0])", reading_path("isaiah-kjv", 41, 1)
    assert_selector ".panel-handle .handle-unit, #sheet_tab_unit", text: /41\s*:1/, visible: :all
  end

  def thread_kept?(thread) = PassageThread.exists?(thread.id) && thread.reload.note.present?

  # As if the page had sat for this many hours and been come back to.
  def later(hours)
    execute_script <<~JS
      window.realNow ||= Date.now.bind(Date)
      Date.now = () => window.realNow() + #{hours} * 3600 * 1000
      document.dispatchEvent(new Event("visibilitychange"))
    JS
  end

  test "the pill is in view at phone width" do
    thread_on 10
    page.driver.browser.manage.window.resize_to(390, 800)
    visit reading_path("isaiah-kjv", 40, 10)
    assert_selector ".thread-pill"
    sleep 0.3
    assert evaluate_script("(() => { const r = document.querySelector('.thread-pill').getBoundingClientRect(); return r.top >= 0 && r.bottom <= innerHeight && r.right <= innerWidth })()")
    assert_selector ".thread-pill .thread-tog", visible: true
  ensure
    page.driver.browser.manage.window.resize_to(1400, 1000)
  end

  test "going back to the reader after changing a thread shows the thread as it now is" do
    visit reading_path("isaiah-kjv", 40, 10)
    click_on "Thread"
    assert_selector ".thread-pill .thread-tog.in"
    visit focus_notes_path(@focus)
    page.go_back
    assert_selector ".thread-pill .thread-label", text: "10"
    assert_no_selector ".thread-start"
  end

  test "clause mode splits only the verse you're on, inside the thread" do
    thread_on 10, 11
    visit reading_path("isaiah-kjv", 40, 10)
    assert_selector ".agg .tv2", count: 2
    keys ";"
    assert_selector ".agg .tv2.cur .clause", minimum: 2
    assert_no_selector ".agg .tv2:not(.cur) .clause"
    keys :arrow_right
    assert_selector ".agg .tv2.cur .clause.current"
  end

  # --- the sheet's third tab

  def note_on(thread, content) = @focus.notes.create!(passage_thread: thread, content:)
  def editor = find("#sheet_pane_thread lexxy-editor [contenteditable]")

  test "the Thread tab shows with an open thread and on a closed thread's verse, and not otherwise" do
    visit reading_path("isaiah-kjv", 40, 10)
    assert_no_selector "#sheet_tab_thread"
    click_on "Thread"
    assert_selector "#sheet_tab_thread", text: /thread · 10/i
    assert_no_selector "#sheet_tab_thread", text: /closed/i

    click_on "sheet_tab_thread"
    assert_selector "#sheet_tab_thread[aria-selected=true]"
    editor.send_keys "Worth keeping."
    click_on "Close the thread"
    assert_selector "#sheet_tab_thread", text: /\(closed\)/i
    assert_selector "#sheet_pane_thread", text: "Closed. Its note can still be written"

    keys :arrow_right # off the closed thread: no tab, and the sheet falls back to the verse's note
    assert_selector ".step-of", text: "11 of"
    assert_no_selector "#sheet_tab_thread"
    assert_selector "#sheet_tab_unit[aria-selected=true]"
    keys :arrow_left # back on it, the tab chosen is still the one shown
    assert_selector "#sheet_tab_thread[aria-selected=true]"

    within("#sheet_pane_thread") { click_on "Reopen" }
    assert_selector "#sheet_pane_thread", text: "Close the thread"
    assert_predicate PassageThread.last, :open?
  end

  test "⇧T and the pill's label open the Thread tab" do
    thread = thread_on 10, note: "Ten."
    visit reading_path("isaiah-kjv", 40, 10)
    assert_selector "#sheet_tab_unit[aria-selected=true]"
    keys "T"
    assert_selector "#sheet_tab_thread[aria-selected=true]"
    assert_predicate thread.reload, :open?
    assert_equal [ 10 ], thread.units.map(&:number) # not taken for t

    click_on "sheet_tab_unit"
    find(".thread-pill button.thread-label").click
    assert_selector "#sheet_tab_thread[aria-selected=true]"

    find(".thread-shut", match: :first).click
    click_on "sheet_tab_unit"
    find(".thread-pill.closed button.thread-label").click
    assert_selector "#sheet_tab_thread[aria-selected=true]"
  end

  test "the thread's note is written in the tab, saved to the thread, and still there on coming back" do
    thread = thread_on 10, 11
    visit reading_path("isaiah-kjv", 40, 10)
    click_on "sheet_tab_thread"
    editor.send_keys "Comfort, said twice."
    assert_selector "#sheet_pane_thread", text: "Saved"
    assert_equal "Comfort, said twice.", thread.reload.note.content.to_plain_text.strip
    assert_equal 0, Note.where.not(unit_id: nil).count

    find(".agg .tv2:not(.cur)").click
    assert_selector ".step-of", text: "11 of"
    assert_selector "#sheet_pane_thread lexxy-editor", text: "Comfort, said twice."

    visit focus_notes_path(@focus)
    assert_text "Comfort, said twice."
    page.go_back
    assert_selector "#sheet_pane_thread lexxy-editor", text: "Comfort, said twice."
    assert_selector "#sheet_pane_thread turbo-frame", count: 1
  end

  test "each thread keeps its own note as the tab changes threads" do
    first = thread_on 10
    note_on first, "About ten."
    first.close!
    second = thread_on 12
    visit reading_path("isaiah-kjv", 40, 10)
    click_on "sheet_tab_thread"
    # with a thread open, the tab is the open one's, wherever you are
    assert_selector "#sheet_tab_thread", text: /thread · 12/i
    editor.send_keys "About twelve."
    within(".now-head") { click_on "Reopen" }

    assert_selector "#sheet_tab_thread", text: /thread · 10/i
    assert_selector "#sheet_pane_thread lexxy-editor", text: "About ten."
    assert_no_selector "#sheet_pane_thread lexxy-editor", text: "About twelve."
    assert_eventually { second.reload.note&.content&.to_plain_text&.strip == "About twelve." }
    assert_equal "About ten.", first.reload.note.content.to_plain_text.strip
  end

  test "the tab names the verses that have notes of their own, as they're written" do
    @focus.notes.create!(unit: verse(10), content: "Ten's own.")
    thread_on 10, 11
    visit reading_path("isaiah-kjv", 40, 11)
    click_on "sheet_tab_thread"
    assert_selector "#sheet_pane_thread", text: "10 has a note of its own, kept apart from this one."

    click_on "sheet_tab_unit"
    find("#sheet_pane_unit lexxy-editor [contenteditable]").send_keys "Eleven's own."
    assert_selector "#sheet_pane_unit", text: "Saved"
    click_on "sheet_tab_thread"
    assert_selector "#sheet_pane_thread", text: "10, 11 have notes of their own, kept apart from this one."
  end

  test "a verse in several closed threads switches between them" do
    older = thread_on 10, 11, note: "Older."
    older.update!(closed_at: 2.days.ago)
    newer = thread_on 10, 13, note: "Newer."
    newer.close!
    visit reading_path("isaiah-kjv", 40, 10)
    assert_selector ".now-head .in-thread", text: "a thread · 10, 13"
    assert_selector "#sheet_tab_thread", text: /10, 13/

    click_on "1 of 2 ›"
    assert_selector ".now-head .in-thread", text: "a thread · 10–11"
    assert_selector ".thread-label", text: "10–11"
    assert_selector "#sheet_tab_thread", text: /10–11/
    assert_selector ".agg .tv2", count: 2
    click_on "2 of 2 ›"
    assert_selector ".now-head .in-thread", text: "a thread · 10, 13"

    click_on "1 of 2 ›"
    keys :arrow_right
    assert_selector ".step-of", text: "11 of"
    assert_no_selector ".head-btn", text: "of 2"
    keys :arrow_left # a new visit to the verse starts at the newest again
    assert_selector ".now-head .in-thread", text: "a thread · 10, 13"
  end

  test "on phones the handle shows the Thread tab, and changing verse goes back to the passage's note" do
    thread = thread_on 10, 11
    page.driver.browser.manage.window.resize_to(390, 800)
    visit reading_path("isaiah-kjv", 40, 10)
    find(".thread-pill button.thread-label").click
    assert_selector ".panel.open #sheet_tab_thread[aria-selected=true]"
    tap_handle
    assert_selector ".panel-handle .handle-thread", text: /thread · 10–11\s*No note yet/i

    tap_handle
    editor.send_keys "Both at once."
    assert_selector "#sheet_pane_thread", text: "Saved"
    tap_handle
    assert_selector ".panel-handle .handle-thread", text: "Both at once."
    assert_equal "Write a note", find(".panel-handle .handle-unit .preview", visible: :all)["textContent"].strip

    find(".agg .tv2:not(.cur)").click
    assert_selector ".panel-handle .handle-unit", text: /40\s*:11/
    assert_no_selector ".panel-handle .handle-thread"
    assert_equal "Both at once.", thread.reload.note.content.to_plain_text.strip
  ensure
    page.driver.browser.manage.window.resize_to(1400, 1000)
  end

  test "a note still saving when its thread's last verse is taken out keeps the verse and the note" do
    thread = thread_on 10
    visit reading_path("isaiah-kjv", 40, 10)
    click_on "sheet_tab_thread"
    editor.click
    # the save is slow, so the removal would overtake it if it didn't wait
    execute_script <<~JS
      const real = window.fetch
      window.fetch = (url, options = {}) => String(url).endsWith("/note") && options.method === "PUT"
        ? new Promise(done => setTimeout(done, 800)).then(() => real(url, options)) : real(url, options)
    JS
    editor.send_keys "Held on to."
    find(".thread-tog").click
    assert_selector "#sheet_pane_thread", text: "Saved"
    sleep 0.5
    assert_selector ".thread-tog.in", text: "✓ 10"
    assert_equal [ 10 ], thread.reload.units.map(&:number)
    assert_equal "Held on to.", thread.note.content.to_plain_text.strip
  end

  # The verse numbers of each paragraph of verses you're not on, as shown.
  def assert_flows(expected)
    assert_eventually { evaluate_script("[...document.querySelectorAll('.agg .tflow')].map(f => [...f.querySelectorAll('.vn')].map(n => n.textContent))") == expected }
  end

  # Each number sits inside the column, and verses of a flow share its paragraph rather than each taking a block.
  def assert_numbers_in_the_text
    assert evaluate_script(<<~JS), "numbers in the column, verses inline"
      (() => {
        const left = document.querySelector(".agg").getBoundingClientRect().left
        return [...document.querySelectorAll(".agg .vn")].every(n => n.getBoundingClientRect().left >= left - 1) &&
          [...document.querySelectorAll(".agg .tflow .tv2")].every(v => getComputedStyle(v).display === "inline")
      })()
    JS
  end

  # Holds back (or fails) the page's requests of one kind, as a slow or broken connection would.
  def tamper(method, path_end, answer)
    execute_script <<~JS
      const real = window.realFetch = window.fetch
      window.fetch = (url, options = {}) => String(url).includes("#{path_end}") && options.method === "#{method}"
        ? #{answer} : real(url, options)
    JS
  end

  def delayed(ms) = "new Promise(done => setTimeout(done, #{ms})).then(() => real(url, options))"

  test "a thread's editor coming back waits for its last save, so it isn't stale" do
    thread = thread_on 10
    note_on thread, "Old."
    thread.close!
    visit reading_path("isaiah-kjv", 40, 10)
    click_on "sheet_tab_thread"
    assert_selector "#sheet_pane_thread lexxy-editor", text: "Old."
    tamper "PUT", "/note", delayed(1500)
    editor.click
    editor.send_keys :end, " New."
    find(".step[title='Verse 11']").click
    assert_no_selector "#sheet_tab_thread"
    find(".step[title='Verse 10']").click
    assert_selector "#sheet_pane_thread lexxy-editor", text: "Old. New.", wait: 5
  end

  test "a change held up by a note that won't save shows the thread's tab, where it says so" do
    thread = thread_on 10
    visit reading_path("isaiah-kjv", 40, 10)
    click_on "sheet_tab_thread"
    tamper "PUT", "/note", "Promise.resolve(new Response('', { status: 500 }))"
    editor.send_keys "Stuck."
    assert_selector "#sheet_pane_thread", text: "Couldn't save"
    click_on "sheet_tab_unit"
    find(".thread-shut").click
    assert_selector "#sheet_tab_thread[aria-selected=true]"
    assert_predicate thread.reload, :open?
  end

  test "the thread's note takes no typing while a change to the thread is on its way" do
    thread_on 10
    visit reading_path("isaiah-kjv", 40, 10)
    click_on "sheet_tab_thread"
    assert_selector "#sheet_pane_thread lexxy-editor"
    tamper "DELETE", "/units/", delayed(800)
    find(".thread-tog").click
    assert_selector "#sheet_pane_thread .composer[inert]"
    assert_no_selector "#sheet_tab_thread"
    assert_no_selector ".composer[inert]", visible: :all
  end

  test "on phones a new chapter starts on the passage's note" do
    thread_on 10
    page.driver.browser.manage.window.resize_to(390, 800)
    visit reading_path("isaiah-kjv", 40, 10)
    find(".thread-pill button.thread-label").click
    assert_selector ".panel.open #sheet_tab_thread[aria-selected=true]"
    visit reading_path("isaiah-kjv", 41, 1)
    assert_selector ".panel-handle .handle-unit", text: /41\s*:1/
    assert_no_selector ".panel-handle .handle-thread"
  ensure
    page.driver.browser.manage.window.resize_to(1400, 1000)
  end

  test "the keyboard keeps its place on Close, Reopen and the switch between threads" do
    older = thread_on 10, 11, note: "Older."
    older.update!(closed_at: 2.days.ago)
    thread_on(10, 13, note: "Newer.").close!
    visit reading_path("isaiah-kjv", 40, 10)
    find(".head-btn", text: "1 of 2").send_keys :enter
    assert_selector ".head-btn:focus", text: "2 of 2"

    click_on "sheet_tab_thread"
    within("#sheet_pane_thread") { find("button", text: "Reopen").send_keys :enter }
    assert_selector "#sheet_pane_thread button:focus", text: "Close the thread"
  end

  # Once the sheet has finished sliding, so the tap lands on its handle.
  def tap_handle
    sleep 0.4
    find(".panel-handle").click
  end

  def assert_eventually
    20.times { return assert(true) if yield; sleep 0.1 }
    assert yield
  end
end
