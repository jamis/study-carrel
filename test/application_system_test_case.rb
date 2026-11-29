require "test_helper"
# Capybara loads its Chrome driver only once a browser starts; the patch needs it now.
require "selenium-webdriver"
require "capybara/selenium/driver"
require "capybara/selenium/driver_specializations/chrome_driver"
require_relative "test_helpers/chrome_reset"

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1000 ]

  def sign_in_as(user)
    visit new_session_path
    fill_in "Email address", with: user.email_address
    fill_in "Password", with: "password"
    click_on "Sign in"
    assert_no_current_path new_session_path
  end
end
