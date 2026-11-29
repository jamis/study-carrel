require "test_helper"

class MarkdownExportTest < ActiveSupport::TestCase
  setup do
    load_isaiah
    @focus = users(:one).foci.start!(title: "What does it mean to be holy?", description: "Set apart, or good?")
  end

  test "renders the focus, quoted verses and converted notes in reading order" do
    @focus.notes.create!(unit: verse(25), content: "<p>Later, <strong>bold</strong> thought.</p>")
    @focus.notes.create!(unit: verse(3), content: "<p>First.</p><ul><li>one</li><li>two</li></ul><h2>Heading</h2><p>Second.</p>")

    md = MarkdownExport.new(@focus).to_s

    assert md.start_with?("# What does it mean to be holy?\n\nSet apart, or good?\n\n## Isaiah 40:3\n\n> The voice of him that crieth")
    assert_operator md.index("## Isaiah 40:3"), :<, md.index("## Isaiah 40:25")
    assert_includes md, "Later, **bold** thought."
    assert_includes md, "- one\n- two"
    assert_includes md, "#### Heading"
    assert md.end_with?("\n")
  end

  test "notes on the focus as a whole come after those on passages" do
    @focus.notes.create!(unit: verse(3), content: "<p>On a verse.</p>")
    @focus.notes.create!(content: "<p>Across them all.</p>")

    md = MarkdownExport.new(@focus).to_s
    assert_includes md, "## On the whole focus\n\nAcross them all."
    assert_operator md.index("On a verse."), :<, md.index("## On the whole focus")
  end

  test "filename comes from the focus title" do
    assert_equal "what-does-it-mean-to-be-holy.md", MarkdownExport.new(@focus).filename
  end

  test "other foci's notes are not included" do
    old = users(:one).foci.create!(title: "Old", made_current_at: 1.day.ago)
    old.notes.create!(unit: verse(1), content: "<p>not mine</p>")
    refute_includes MarkdownExport.new(@focus).to_s, "not mine"
  end

  test "a thread's note is headed by its verses, each run quoted as one block, a gap between" do
    thread = PassageThread.start!(@focus, verse(3))
    [ 4, 6 ].each { thread.add!(verse(it)) }
    @focus.notes.create!(passage_thread: thread, content: "<p>One point.</p>")
    @focus.notes.create!(unit: verse(3), content: "<p>Just this verse.</p>")

    md = MarkdownExport.new(@focus).to_s
    assert_includes md, "## Isaiah 40:3–4, 6\n\n> #{verse(3).body}\n> #{verse(4).body}\n\n…\n\n> #{verse(6).body}\n\nOne point."
    assert_operator md.index("## Isaiah 40:3–4, 6"), :<, md.index("## Isaiah 40:3\n")
  end

  test "a thread with no note is left out" do
    PassageThread.start!(@focus, verse(3))
    assert_not_includes MarkdownExport.new(@focus).to_s, "## Isaiah"
  end
end
