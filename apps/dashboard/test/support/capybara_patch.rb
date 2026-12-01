# Taken from https://github.com/teamcapybara/capybara/issues/2865
# to resolve the issue. Capybara 3.40.0 (the latest at the time of writing)
# fails in github actions. The fix may have been merged, but is not released
# at this time, so this patch is here as a workaround.
module CapybaraPatch
  private

  def execute_cdp(cmd, params = {})
    return super unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

    super("Network.clearBrowserCookies")
    return unless params[:storageTypes].include?("local_storage")

    super(cmd, { origin: Capybara.current_session.server.base_url, storageTypes: "local_storage" })
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(CapybaraPatch)