require "application_system_test_case"

# Each test starts clean: what the reset between them has to see to (see test_helpers/chrome_reset).
class SessionResetTest < ApplicationSystemTestCase
  setup do
    sign_in_as users(:one)
    execute_script "localStorage.setItem('left-behind', 'yes')"
  end

  test "resetting the browser signs out and empties local storage" do
    assert_reset_clears_everything
  end

  test "so does a reset from a blank page" do
    visit "about:blank"
    assert_reset_clears_everything
  end

  test "and one with a confirmation left open" do
    execute_script "setTimeout(() => confirm('Sure?'))"
    sleep 0.2
    assert_reset_clears_everything
  end

  test "and one whose window has been closed" do
    switch_to_window(open_new_window)
    current_window.close
    assert_reset_clears_everything
  end

  private

  def assert_reset_clears_everything
    Capybara.reset_sessions!

    visit foci_path
    assert_current_path new_session_path
    assert_nil evaluate_script("localStorage.getItem('left-behind')")
  end
end
