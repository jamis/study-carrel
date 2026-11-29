require "application_system_test_case"

class ThreadsTest < ApplicationSystemTestCase
  setup do
    load_isaiah
    @focus = users(:one).foci.start!(title: "Holy")
    sign_in_as users(:one)
  end

  def keys(*keys) = page.driver.browser.action.send_keys(*keys).perform

  def thread_on(*numbers)
    PassageThread.start!(@focus, verse(numbers.first)).tap { |thread| numbers.drop(1).each { thread.add!(verse(it)) } }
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

    keys "c"
    assert_selector ".thread-start", text: "Thread"
    assert_predicate PassageThread.last, :closed?
  end

  test "closing a thread keeps it read together on its verses, with Reopen on the pill" do
    thread = thread_on 10, 11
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
    thread = thread_on 10, 11
    thread.close!
    visit reading_path("isaiah-kjv", 40, 11)
    assert_selector ".thread-pill.closed"
    keys "t"
    assert_selector ".thread-pill:not(.closed) .thread-tog.in", text: "✓ 11"
    assert_predicate thread.reload, :open?
  end

  test "on a verse no thread holds, Thread offers the threads closed in this chapter, or a new one" do
    old = thread_on 10, 11
    old.update!(closed_at: 2.days.ago)
    newer = thread_on 13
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
    old = thread_on 10, 11
    old.close!
    visit reading_path("isaiah-kjv", 40, 20)
    click_on "Thread"
    click_on "New thread with 20"
    assert_selector ".thread-pill .thread-label", text: "20"
    assert_equal [ 20 ], PassageThread.open.first.units.map(&:number)
    assert_predicate old.reload, :closed?
  end

  test "a verse in another closed thread, with one open, offers Reopen by the reference" do
    closed = thread_on 10, 11
    closed.close!
    open = thread_on 13
    visit reading_path("isaiah-kjv", 40, 10)

    assert_selector ".now-head .in-thread.was", text: "a thread · 10–11"
    assert_selector ".agg .tv2", count: 2
    within(".now-head") { click_on "Reopen" }
    assert_selector ".thread-pill .thread-label", text: "10–11"
    assert_predicate closed.reload, :open?
    assert_predicate open.reload, :closed?
  end

  test "an open thread from another chapter shows on the pill and can be closed, but offers no add" do
    thread_on 10
    visit reading_path("isaiah-kjv", 41, 1)
    assert_selector ".thread-pill .thread-label", text: "10"
    assert_no_selector ".thread-tog"
    assert_selector ".tpreview", text: /thread · isaiah 40:10\s+· in another chapter/i
    find(".thread-shut").click
    assert_selector ".thread-start"
    assert_predicate PassageThread.last, :closed?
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
end
