require 'test_helper'

module Admin
  class RecordsHelperTest < ActionView::TestCase
    include Admin::RecordsHelper

    test 'links to a switched resource keep Turbo, and links to an old screen turn it off' do
      assert_equal({ admin_songs_link: true }, admin_resource_link_data(:song, admin_songs_link: true))

      # 新しい一覧を持たない（旧レイアウトのままの）リソース。S7 で旧画面ごと消える
      old_key = Admin::ResourceRegistry.all.values.find { |resource| resource.list.blank? }&.key
      skip 'every resource is on the new screen' unless old_key

      assert_equal({ admin_link: true, turbo: false }, admin_resource_link_data(old_key, admin_link: true))
    end

    test 'an abbreviation hides the short mark from screen readers and reads the words instead' do
      render html: admin_abbr('+2', 'ほか2人')

      assert_select 'span[aria-hidden="true"]', text: '+2'
      assert_select 'span.sr-only', text: 'ほか2人'
      assert_select '[aria-label]', 0
    end
  end
end
