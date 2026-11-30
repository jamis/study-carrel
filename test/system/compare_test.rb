require "application_system_test_case"

class CompareTest < ApplicationSystemTestCase
  setup do
    load_isaiah
    @focus = users(:one).foci.start!(title: "Waiting")
    @fade = @focus.notes.create!(unit: verse(6), content: "All flesh is grass")
    @wither = @focus.notes.create!(unit: verse(7), content: "The withering comes from God too")
    @stands = @focus.notes.create!(unit: verse(8), content: "The word stands")
    @counsel = @focus.notes.create!(unit: verse(13), content: "Who hath directed the Spirit?")
    @group = @fade.group_with!(@wither)
    sign_in_as users(:one)
  end

  # Keys to the page, not to an element (which Selenium may click first).
  def keys(*keys) = page.driver.browser.action.send_keys(*keys).perform

  test "comparing notes: into a group of its, a new group of two, naming one, and back" do
    visit focus_notes_path(@focus, at: @wither.id) # opened on 40:7, the cursor on it
    assert_selector ".rr-row.here", text: "The withering"

    keys "g"
    within(".rr-cmp-card") do
      assert_selector ".rr-ref", text: /Isaiah 40:7/i
      assert_selector ".cmp-group", count: 1
      assert_selector ".cmp-group .lf", text: /group A All flesh is grass/i
      assert_selector ".cmp-with", text: "with 40:6"
      assert_selector ".cmp-group .cmp-count", text: "(2)" # 40:6 and the note you're on
    end
    assert_no_selector ".rr-row.here", visible: true

    # j to 40:6 (already in group 1), then 40:8: put it in group 1.
    keys "j", "j"
    assert_selector ".rr-row.cursor", text: "The word stands"
    keys "1"
    assert_selector ".rr-row.cursor .rr-cmp-tools .rr-cmp-acts .cmp-put.on", text: "1"
    assert_selector ".rr-cmp-card .cmp-with", text: "with 40:6, 40:8"
    assert_selector ".rr-cmp-card .cmp-group:first-child .cmp-count", text: "(3)"
    assert_equal [ @group ], @stands.labels.reload

    # On to 40:13: a new group of the two.
    keys "j", "+"
    assert_selector ".rr-cmp-card .cmp-group", count: 2
    new_group = (@counsel.labels.reload & @wither.labels.reload).sole
    assert_nil new_group.name
    assert_selector ".rr-cmp-card .cmp-group:nth-child(2) .lf", text: /group B The withering comes from God too/i

    # Naming it; a name already taken is refused, saying so.
    @fade.label!("fading")
    within(".rr-cmp-card .cmp-group:nth-child(2)") do
      click_on "name it"
      find(".cmp-name").send_keys "Fading", :enter
      assert_text "You already have a label called “Fading”."
      find(".cmp-name").send_keys [ :control, "a" ], "counsel", :enter
    end
    assert_selector ".rr-cmp-card .cmp-group:nth-child(2)", text: "counsel"
    assert_equal "counsel", new_group.reload.name

    # Taking 40:8 back out, with the mouse.
    find(".rr-row", text: "The word stands").find(".cmp-put", text: "1").click
    assert_selector ".rr-cmp-card .cmp-with", text: "with 40:6"
    assert_selector ".rr-cmp-card .cmp-group:first-child .cmp-count", text: "(2)"
    assert_empty @stands.labels.reload

    # Enter moves the card to the note at the cursor; the × goes back to the reread, on it.
    keys :enter
    assert_selector ".rr-cmp-card .rr-ref", text: /Isaiah 40:13/i
    find(".rr-cmp-card .cmp-close").click
    assert_no_selector ".rr-cmp-card", visible: true
    assert_selector ".rr-row.here", text: "Who hath directed"
    assert_selector ".rr-row.here .rr-chip", text: "counsel"
  end

  test "a group's count is the notes carrying its label, even those a ?label= filter hides; a group of one has none" do
    other = @wither.group_with!(@counsel) # 40:7 and 40:13; the filter below shows only @group's notes
    visit focus_notes_path(@focus, label: @group.id, at: @wither.id)
    assert_no_selector ".rr-row", text: "Who hath directed"
    keys "g"
    within(".rr-cmp-card .cmp-group[data-label-id='#{other.id}']") do
      assert_selector ".cmp-with", text: "just this note, so far"
      assert_selector ".cmp-count", text: "(2)"
      assert_selector ".cmp-count[aria-label='2 notes carry this label']"
    end
    keys :escape
    keys "g"

    @stands.label!("solo")
    visit focus_notes_path(@focus, at: @stands.id)
    keys "g"
    assert_selector ".rr-cmp-card .cmp-group", text: /solo/i
    assert_no_selector ".rr-cmp-card .cmp-count"
  end

  test "the card keeps the held note to a line each, the whole entry over it with p or a click; Esc closes it, then goes back" do
    measured = @focus.notes.create!(unit: verse(12), content: "The scale is the point")
    visit focus_notes_path(@focus, at: measured.id)
    find(".rr-row.here").hover # its verbs, shown on the note pointed at
    within(".rr-row.here") { click_on "Compare" }
    assert_selector ".rr-cmp-card .cmp-band.cut"
    assert_no_selector ".cmp-entry", visible: true
    keys "p"
    within(".rr-cmp-card .cmp-entry.open") do
      assert_text "weighed the mountains in scales"
      assert_selector ".rr-ref", text: /Isaiah 40:12/i
      assert_text "The scale is the point"
    end
    keys :escape
    assert_no_selector ".cmp-entry", visible: true
    assert_selector ".comparing"

    # A click on either line opens it; a click on it, or moving the cursor, puts it away.
    find(".rr-cmp-card .rr-note.cmp-line").click
    assert_selector ".cmp-entry.open", text: "weighed the mountains in scales"
    find(".cmp-entry").click
    assert_no_selector ".cmp-entry", visible: true
    find(".rr-cmp-card .rr-passage.cmp-line").click
    assert_selector ".cmp-entry.open"
    keys "j"
    assert_no_selector ".cmp-entry", visible: true

    keys :escape
    assert_no_selector ".comparing"
  end

  test "a row's passage cut off opens over it with P or a click; Esc, a click or moving on puts it away" do
    @focus.notes.create!(unit: verse(12), content: "The scale is the point")
    # Narrow enough that 40:12 runs past the two lines a row keeps.
    page.current_window.resize_to(900, 1000)
    visit focus_notes_path(@focus, at: @wither.id)
    keys "g"
    keys "j", "j", "j"
    assert_selector ".rr-row.cursor", text: "The scale is the point"
    assert_selector ".rr-row.cursor .rr-passage.cut"
    keys "P"
    assert_selector ".rr-row.cursor .rr-peek", text: "and the hills in a balance"
    keys :escape
    assert_no_selector ".rr-peek"
    assert_selector ".comparing"

    find(".rr-row.cursor .rr-passage").click
    assert_selector ".rr-row.cursor .rr-peek"
    keys "j"
    assert_no_selector ".rr-peek"
    assert_selector ".rr-row.cursor", text: "Who hath directed"

    # A click on another row's passage moves the cursor there and opens it; a click on it puts it away.
    find(".rr-row", text: "The scale is the point").find(".rr-passage").click
    assert_selector ".rr-row.cursor .rr-peek", text: "and the hills in a balance"
    find(".rr-peek").click
    assert_no_selector ".rr-peek"
    assert_selector ".rr-row.cursor", text: "The scale is the point"
  ensure
    page.current_window.resize_to(1400, 1000)
  end

  test "on a phone the page head stays fixed at the top, clear of the ⋯, and the card sticks just under it" do
    10.times { |i| @focus.notes.create!(unit: verse(20 + i), content: "Another note #{i}") }
    page.current_window.resize_to(400, 800)
    visit focus_notes_path(@focus, at: @wither.id)
    keys "g"
    assert_selector ".rr-cmp-card .cmp-close"
    page.execute_script("window.scrollTo(0, 600)")
    sleep 0.3
    box = page.evaluate_script(<<~JS)
      (() => {
        const r = sel => document.querySelector(sel).getBoundingClientRect()
        const head = r(".page-head"), card = r(".rr-cmp-card"), done = r(".rr-cmp-card .cmp-close"), menu = r(".rail .menu-btn")
        const trail = r(".page-head .page-trail")
        return { headTop: head.top, headBottom: head.bottom, cardTop: card.top, doneRight: done.right, menuLeft: menu.left,
                 menuTop: menu.top, menuBottom: menu.bottom, trailRight: trail.right }
      })()
    JS
    assert_equal 0, box["headTop"], "the head scrolled away"
    assert_in_delta box["headBottom"], box["cardTop"], 1, "the card isn't just under the head"
    assert_operator box["menuTop"], :>=, box["headTop"]
    assert_operator box["menuBottom"], :<=, box["headBottom"], "the ⋯ isn't inside the head"
    assert_operator box["trailRight"], :<=, box["menuLeft"], "the trail runs under the ⋯"
  ensure
    page.current_window.resize_to(1400, 1000)
  end

  test "comparing with other notes under tabs: back and forth between them, the one used longest ago giving way, x putting one away" do
    visit focus_notes_path(@focus, at: @wither.id)
    keys "g"
    assert_selector ".cmp-tab", count: 1
    assert_selector ".cmp-tab.on .cmp-tab-ref", text: /40:7/

    # Compare with this, on a row: under a tab of its own; the note left is back in the list, under its tab.
    find(".rr-row", text: "Who hath directed").find(".rr-cmp-hold").click
    assert_selector ".rr-cmp-card .cmp-head .rr-ref", text: /Isaiah 40:13/i
    assert_equal %w[40:7 40:13], all(".cmp-tab-ref").map { it.text.strip }
    assert_selector ".rr-row", text: "The withering" do |row|
      row.assert_selector ".rr-cmp-hold.rr-held", text: "Comparing · go to its tab"
    end

    keys "["
    assert_selector ".cmp-tab.on .cmp-tab-ref", text: /40:7/
    assert_selector ".rr-row.here", text: "The withering", visible: :all
    keys "]"
    assert_selector ".cmp-tab.on .cmp-tab-ref", text: /40:13/

    # A third with Enter; a fourth sends away the one used longest ago (40:7), not the one you're on.
    find(".rr-row", text: "The word stands").click
    keys :enter
    assert_equal %w[40:7 40:13 40:8], all(".cmp-tab-ref").map { it.text.strip }
    find(".rr-row", text: "All flesh is grass").find(".rr-cmp-hold").click
    assert_equal %w[40:13 40:8 40:6], all(".cmp-tab-ref").map { it.text.strip }
    assert_selector ".cmp-tab.on .cmp-tab-ref", text: /40:6/

    # x lets the note you're on go, onto the tab beside it; letting go of the last leaves.
    keys "x"
    assert_equal %w[40:13 40:8], all(".cmp-tab-ref").map { it.text.strip }
    assert_selector ".cmp-tab.on .cmp-tab-ref", text: /40:8/
    keys "x", "x"
    assert_no_selector ".comparing"
    assert_selector ".rr-row.here", text: "Who hath directed"
  end

  test "leaving with notes still under tabs leaves no Compare with this buttons behind on their rows" do
    visit focus_notes_path(@focus, at: @wither.id)
    keys "g"
    find(".rr-row", text: "Who hath directed").find(".rr-cmp-hold").click
    find(".rr-row", text: "The word stands").find(".rr-cmp-hold").click
    assert_selector ".rr-cmp-hold", text: "Comparing · go to its tab", count: 2

    find(".rr-cmp-card .cmp-close").click
    assert_no_selector ".comparing"
    assert_no_selector ".rr-cmp-hold"
  end

  test "coming back on a note held keeps the tabs; on any other note starts afresh" do
    visit focus_notes_path(@focus, at: @wither.id)
    keys "g"
    find(".rr-row", text: "Who hath directed").find(".rr-cmp-hold").click
    assert_equal %w[40:7 40:13], all(".cmp-tab-ref").map { it.text.strip }

    find(".rr-cmp-card .cmp-close").click
    assert_selector ".rr-row.here", text: "Who hath directed"
    keys "g"
    assert_equal %w[40:7 40:13], all(".cmp-tab-ref").map { it.text.strip }

    find(".rr-cmp-card .cmp-close").click
    keys "k"
    assert_selector ".rr-row.here", text: "The word stands"
    keys "g"
    assert_equal %w[40:8], all(".cmp-tab-ref").map { it.text.strip }
  end

  test "a note's labels as pills on every note, and a note on the card shown when pointed at" do
    whole = @focus.notes.create!(content: "Fading and standing")
    whole.join!(@group)
    visit focus_notes_path(@focus, at: @wither.id)

    within(".rr-row.here") { assert_selector ".rr-chip .lf", exact_text: "group A" }
    within("#reread_note_#{@fade.id}") do
      assert_selector ".rr-chip .lf", exact_text: "group A"
      assert_no_selector ".rr-chip-take"
    end
    within("#reread_note_#{@stands.id}") { assert_no_selector ".rr-chip" }
    within("#reread_note_#{whole.id}") { assert_selector ".rr-ref", text: /Focus 1 · /i }

    # On the Compare card, pointing at one of a group's notes shows it, to compare with.
    keys "g"
    find(".rr-cmp-card .cmp-jump", text: "40:6").hover
    within(".fn-pop") do
      assert_text "The voice said, Cry"
      click_on "Compare with this"
    end
    assert_selector ".rr-cmp-card .cmp-tab.on", text: "40:6"

    # Putting another note in the group gives it the pill.
    find("#reread_note_#{@stands.id} .cmp-put[data-put='#{@group.id}']").click
    assert_selector "#reread_note_#{@stands.id} .rr-chip .lf", exact_text: "group A"
  end

  test "tapping a pill on a note puts the one you're on in its group, and again takes it out" do
    visit focus_notes_path(@focus, at: @stands.id)
    keys "g"
    assert_selector ".rr-cmp-card .cmp-group", count: 0

    pill = "#reread_note_#{@fade.id} .rr-chip[data-label-id='#{@group.id}']"
    assert_no_selector "#{pill}.cmp-on"
    find(pill).click
    assert_selector "#{pill}.cmp-on"
    assert_selector ".rr-cmp-card .cmp-group", count: 1
    assert_selector ".rr-cmp-card .cmp-with", text: "with 40:6, 40:7"
    assert_selector ".rr-cmp-card .cmp-count", text: "(3)"
    assert_equal [ @group ], @stands.labels.reload
    assert_selector ".rr-cmp-card" # still comparing, not rereading the label
    assert_no_selector ".rr-filter-band", visible: true

    find(pill).click
    assert_no_selector "#{pill}.cmp-on"
    assert_selector ".rr-cmp-card .cmp-group", count: 0
    assert_empty @stands.labels.reload
  end

  test "a pill still rereads its label's notes outside Compare" do
    visit focus_notes_path(@focus, at: @fade.id)
    find("#reread_note_#{@fade.id} .rr-chip-face").click
    assert_selector ".rr-filter-band"
    assert_empty @stands.labels.reload
  end

  test "pills by keyboard keep focus, and are plain again once Compare is left" do
    visit focus_notes_path(@focus, at: @stands.id)
    keys "g"
    pill = "#reread_note_#{@fade.id} .rr-chip[data-label-id='#{@group.id}']"
    find(pill).send_keys(:enter)
    assert_selector "#{pill}.cmp-on"
    assert_equal [ @group ], @stands.labels.reload
    assert_equal "true", find(pill)["aria-pressed"]
    assert page.evaluate_script("document.activeElement.matches(#{pill.to_json})")

    keys "g"
    assert_no_selector ".rr-cmp-card", visible: true
    assert_nil find(pill)["role"]
    assert_nil find("#{pill} .rr-chip-face")["tabindex"]
  end

  test "a label added from the card goes on the note you're on alone, as a new group" do
    visit focus_notes_path(@focus, at: @stands.id)
    keys "g"
    assert_selector ".rr-cmp-card .cmp-group", count: 0

    find(".rr-cmp-card .cmp-add").click
    assert_selector ".rr-picker input:focus"
    find(".rr-picker input").send_keys "Standing", :enter

    assert_selector ".rr-cmp-card .cmp-group", text: "Standing"
    assert_equal [ "Standing" ], @stands.labels.reload.map(&:name)
    assert_equal [ @group ], @fade.labels.reload
    assert_selector ".rr-picker", visible: :hidden
    assert_selector ".rr-cmp-card" # still comparing
    # The row's number for the new group, to put another note in it.
    assert_selector "#reread_note_#{@fade.id} .cmp-put[data-put]", count: 1
  end

  test "l labels the note you're on, from Compare, choosing one of your labels" do
    @counsel.label!("counsel")
    visit focus_notes_path(@focus, at: @wither.id)
    keys "g"
    keys "l"
    assert_selector ".rr-picker input:focus"
    find(".rr-picker input").send_keys "counsel", :enter

    assert_selector ".rr-cmp-card .cmp-group", count: 2
    assert_selector ".rr-cmp-card .cmp-with", text: "with 40:13"
    assert_includes @wither.labels.reload.map(&:name), "counsel"
    assert_equal [ "counsel" ], @counsel.labels.reload.map(&:name)
  end

  test "+ label on another note labels that note alone, and it can then take part like any pill" do
    visit focus_notes_path(@focus, at: @wither.id)
    keys "g"
    row = "#reread_note_#{@stands.id}"
    find("#{row} .cmp-add").click
    within(".rr-picker") do
      assert_selector "input:focus"
      assert_selector "input[placeholder*='40:8']"
      find("input").send_keys "Promise", :enter
    end

    assert_selector "#{row} .rr-chip .lf", text: "Promise"
    assert_selector "#{row} .rr-chip.cmp-fresh"
    assert_equal [ "Promise" ], @stands.labels.reload.map(&:name)
    assert_equal [ @group ], @wither.labels.reload # the note you're on is untouched
    assert_selector ".rr-cmp-card .cmp-group", count: 1
    assert_no_selector "#{row} .rr-chip.cmp-on"

    # A tap on its pill puts the note you're on in that group, as for any other pill.
    find("#{row} .rr-chip").click
    assert_selector "#{row} .rr-chip.cmp-on"
    assert_selector ".rr-cmp-card .cmp-group", count: 2
    assert_includes @wither.labels.reload.map(&:name), "Promise"
  end

  test "the cursor's note takes l; its picker leaves out the labels it already has" do
    @stands.label!("Promise")
    @counsel.label!("Hope")
    visit focus_notes_path(@focus, at: @wither.id)
    keys "g", "j", "j" # 40:8
    assert_selector ".rr-row.cursor", text: "The word stands"
    keys "l"
    within(".rr-picker") do
      assert_selector "input[placeholder*='40:8']"
      assert_no_selector ".rr-pick", text: "Promise"
      assert_selector ".rr-pick", text: "Hope"
    end
    keys :escape
    assert_selector ".rr-picker", visible: :hidden
    assert_selector ".rr-cmp-card" # Esc put away the picker only
  end

  test "a thread's note is compared like any other: its reference and first verse on the band, and it can join a group" do
    thread = PassageThread.start!(@focus, verse(10)).tap { it.add!(verse(11)); it.add!(verse(13)) }
    thread_note = @focus.notes.create!(passage_thread: thread, content: "Comfort in the middle")
    thread.close!
    visit focus_notes_path(@focus, at: thread_note.id)
    assert_selector ".rr-row.here", text: "Comfort in the middle"

    keys "g"
    within(".rr-cmp-card") do
      assert_selector ".rr-ref", text: /Isaiah 40:10–11, 13/i
      assert_selector ".cmp-line", text: /#{verse(10).body[0, 20]}/
      assert_no_text verse(11).body[0, 20]
    end
    # The note on the thread makes a new group with another.
    find(".rr-row", text: "The word stands").find(".cmp-put", text: "+").click
    assert_selector ".rr-cmp-card .cmp-with", text: "with 40:8"
    group = (thread_note.labels.reload & @stands.labels.reload).sole
    assert_nil group.name
  end

  test "a thread's verses are numbered wherever Compare shows them, with what's left out; a single verse's aren't" do
    thread = PassageThread.start!(@focus, verse(10)).tap { it.add!(verse(11)); it.add!(verse(13)) }
    thread_note = @focus.notes.create!(passage_thread: thread, content: "Comfort in the middle")
    thread.close!
    @stands.group_with!(thread_note)
    visit focus_notes_path(@focus, at: @stands.id)
    keys "g"

    # A single verse, held: no numbers.
    assert_selector ".cmp-band .cmp-line", text: /#{verse(8).body[0, 20]}/
    assert_no_selector ".rr-cmp-card .rr-verse", visible: :all

    # Pointed at on the card.
    find(".rr-cmp-card .cmp-jump", text: "40:10").hover
    within(".fn-pop") { assert_numbered 10, 11, 13 }
    keys :escape

    # Its passage, cut off in the list, opened.
    keys "j", "j", "j" # past 40:6 and 40:7, over the held note
    assert_selector ".rr-row.cursor", text: "Comfort in the middle"
    keys "P"
    within(".rr-row.cursor .rr-peek") { assert_numbered 10, 11, 13 }
    keys :escape

    # Held: the first verse's number on the band's line, all of them in the whole entry.
    keys :enter
    assert_selector ".cmp-band .cmp-line.rr-thread-passage .rr-verse", count: 1
    assert_selector ".cmp-band .cmp-line .rr-verse[data-n='10']"
    keys "p"
    within(".cmp-entry.open") { assert_numbered 10, 11, 13 }
  end

  test "a thread of two or more verses opens whole from the card, even when its line and note fit; one verse that fits doesn't" do
    [ 10, 11 ].each { verse(it).update!(body: "Verse #{it}, short.") }
    thread = PassageThread.start!(@focus, verse(10)).tap { it.add!(verse(11)) }
    note = @focus.notes.create!(passage_thread: thread, content: "Brief")
    visit focus_notes_path(@focus, at: note.id)
    keys "g"
    assert_selector ".rr-cmp-card .cmp-band.cut"
    keys "p"
    assert_selector ".cmp-entry.open .rr-verse[data-n='11']"
    keys :escape

    thread.remove!(verse(11))
    visit focus_notes_path(@focus, at: note.id)
    keys "g"
    assert_selector ".rr-cmp-card .cmp-line", text: "Verse 10, short."
    assert_no_selector ".cmp-band.cut"
  end

  test "a thread's paragraphs stand a little apart in its entry" do
    verse(10).update!(body: "Roses are red,\nviolets are blue.")
    thread = PassageThread.start!(@focus, verse(10)).tap { it.add!(verse(11)) }
    note = @focus.notes.create!(passage_thread: thread, content: "Two parts")
    visit focus_notes_path(@focus, at: note.id)
    assert_selector ".rr-row.here .rr-flow", count: 2
    first, second = all(".rr-row.here .rr-flow").map { evaluate_script("arguments[0].getBoundingClientRect().toJSON()", it) }
    assert_operator second["top"] - first["bottom"], :>=, 5
  end

  # A thread's passage as shown here: each verse with its number drawn before it, and the line for what's left out.
  def assert_numbered(*numbers)
    numbers.each do |number|
      verse = find(".rr-thread-passage .rr-verse[data-n='#{number}']")
      assert_not_equal "none", evaluate_script("getComputedStyle(arguments[0], '::before').content", verse)
    end
    assert_selector ".rr-thread-passage .rr-gap[data-gap='⋯ 12 left out']"
  end
end
