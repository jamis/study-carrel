# Between tests Capybara clears the browser's cookies and local storage with the origin "*", which Chrome 158 refuses
# ("* is not a valid URL"). So clear the cookies by themselves, and the storage of the app's server, the only origin
# the tests use. Delete this once a Capybara release has the fix (teamcapybara/capybara#2865).
module ChromeReset
  private

  def execute_cdp(command, params = {})
    return super unless command == "Storage.clearDataForOrigin" && params[:origin] == "*"

    super("Network.clearBrowserCookies")
    server = Capybara.current_session.server
    super(command, params.merge(origin: server.base_url)) if server
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeReset)
