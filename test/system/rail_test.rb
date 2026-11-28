require "application_system_test_case"

class RailTest < ApplicationSystemTestCase
  setup do
    TextLoader.load_collections(Rails.root.join("db/texts/collections.yml"))
    TextLoader.new("work: Genesis\nedition: KJV\ncollection: old-testament\nposition: 1\n\nsection: 1\n1. Let there be light.\n2. And there was light.\n").load
    users(:one).foci.start!(title: "Holy")
    sign_in_as users(:one)
  end

  test "the labels open from an icon, not the rail's blank stretch, and stay while the pointer is on the rail" do
    visit library_path
    find(".rail").hover # its middle, between Kept and the foot
    assert_no_selector ".rail.labels"
    assert_no_selector ".rail-label", text: "Your focuses"

    find(".rail-btn[aria-label='Your focuses']").hover
    assert_selector ".rail.labels .rail-label", text: "Your focuses"
    find(".rail").hover
    assert_selector ".rail.labels"

    find("main, .page", match: :first).hover
    assert_no_selector ".rail.labels"
  end

  test "Random opens the places to pick from, the default first" do
    visit work_path("genesis-kjv")
    find(".rail-random .rail-btn").click
    within("#rail-random") do
      assert_text(/pick randomly from/i)
      assert_selector ".menu-item:first-of-type.menu-default", text: "Genesis"
      click_on "Genesis"
    end
    assert_selector ".lectio"
    assert_current_path %r{/read/genesis-kjv/}
  end

  test "the account at the foot of the rail holds light/dark and sign out" do
    visit library_path
    find(".rail-foot .rail-btn").click
    dark = evaluate_script("document.documentElement.dataset.theme")
    within("#rail-me") { click_on "Light / dark" } # it stays open, to toggle back
    assert_not_equal dark, evaluate_script("document.documentElement.dataset.theme")
    within("#rail-me") { click_on "Sign out" }
    assert_current_path new_session_path
  end

  test "on a phone a page's head stays fixed at the top while it scrolls, with the content starting under it" do
    page.current_window.resize_to(400, 800)
    visit archived_foci_path
    first = page.evaluate_script("document.querySelector('.page-head').nextElementSibling.getBoundingClientRect().top")
    assert_operator first, :>=, 44, "the content starts under the head"
    page.execute_script("document.body.style.minHeight = '3000px'; window.scrollTo(0, 500)")
    sleep 0.2
    assert_equal 0, page.evaluate_script("document.querySelector('.page-head').getBoundingClientRect().top")
    assert page.evaluate_script("document.querySelector('.page-head .page-trail').getBoundingClientRect().right <= document.querySelector('.rail .menu-btn').getBoundingClientRect().left")
    # The ⋯ is on top of the bar, not under it: a tap reaches it and opens the menu.
    assert page.evaluate_script("(() => { const b = document.querySelector('.rail .menu-btn').getBoundingClientRect(); return !!document.elementFromPoint(b.left + b.width / 2, b.top + b.height / 2).closest('.menu-btn') })()")
    find(".rail .menu-btn").click
    assert_selector ".rail .menu-panel.open"
  ensure
    page.current_window.resize_to(1400, 1000)
  end
end
