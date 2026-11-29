require "test_helper"
require "capybara/selenium/driver"

# Chrome 158 以降は Storage.clearDataForOrigin の origin に「*」を受け付けず、Capybara 3.40（公開済みの最新）の
# ChromeDriver#reset! がテストの後始末で毎回エラーになる。Cookie はブラウザ全体から消し、
# ほかの保存領域はテスト用サーバーの origin を指定して消す
module ChromeStorageResetWithoutWildcard
  private

  def execute_cdp(cmd, params = {})
    return super unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

    super("Network.clearBrowserCookies")
    storage_types = params[:storageTypes].to_s.split(",") - ["cookies"]
    origin = Capybara.current_session.server&.base_url
    super("Storage.clearDataForOrigin", origin:, storageTypes: storage_types.join(",")) if origin && storage_types.any?
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeStorageResetWithoutWildcard)

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  # Selenium のブラウザはテストをまたいで使い回されるので、前のテストが変えた窓の大きさや表示幅の上書きが残る。
  # 各テストの初めに、そのクラスが宣言した大きさへ戻す
  class_attribute :window_size, instance_writer: false, default: [1400, 1400]

  def self.driven_by(driver, screen_size: [1400, 1400], **)
    self.window_size = screen_size
    super
  end

  # CI には画面がないので、画面なしの Chrome で動かす（手元では、動きを目で追えるように画面のある Chrome で動かす）
  driven_by :selenium, using: ENV['CI'].present? ? :headless_chrome : :chrome, screen_size: [1400, 1400]

  setup do
    next unless page.driver.is_a?(Capybara::Selenium::Driver)

    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.driver.browser.manage.window.resize_to(*window_size)
  end
end
