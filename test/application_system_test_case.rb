require "test_helper"

# Capybara 3.40 clears storage with a wildcard origin that Chrome 158 rejects.
# Remove this fallback when Capybara fixes https://github.com/teamcapybara/capybara/issues/2865.
module ChromeSessionReset
  def reset!
    super
  rescue Selenium::WebDriver::Error::InvalidArgumentError => error
    raise unless error.message.start_with?("invalid argument: * is not a valid URL")

    quit
  end
end

if Capybara::VERSION == "3.40.0"
  require "capybara/selenium/driver_specializations/chrome_driver"
  Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeSessionReset)
end

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  browser = ENV["SYSTEM_TEST_HEADED"] == "1" ? :chrome : :headless_chrome
  driven_by :selenium, using: browser, screen_size: [ 1400, 1400 ] do |options|
    options.add_argument("--window-size=1400,1400")
    # Xvfb has no hardware display; keep Chrome on its software compositor in CI.
    options.add_argument("--disable-gpu") if ENV["SYSTEM_TEST_HEADED"] == "1"
    options.add_argument("--enable-logging") if ENV["CHROME_LOG_FILE"].present?
    options.binary = ENV["SYSTEM_TEST_CHROME_BINARY"] if ENV["SYSTEM_TEST_CHROME_BINARY"].present?
  end

  teardown do
    page.current_window.resize_to(*@original_browser_size) if @original_browser_size
  end

  private

  def resize_browser_to(*size)
    window = page.current_window
    @original_browser_size ||= window.size
    window.resize_to(*size)
  end
end
