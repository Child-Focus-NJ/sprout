# Chrome 158+ rejects the "*" origin that Capybara 3.40 sends to Storage.clearDataForOrigin when it
# resets the browser after each scenario, which fails every JS scenario in the After hook.
# Capybara has already left the page by then, so clear cookies directly to keep scenarios signed out.
module ChromeResetWithoutWildcardOrigin
  def reset!
    super
  rescue Selenium::WebDriver::Error::InvalidArgumentError => e
    raise unless e.message.include?("is not a valid URL")

    execute_cdp("Network.clearBrowserCookies")
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeResetWithoutWildcardOrigin)
