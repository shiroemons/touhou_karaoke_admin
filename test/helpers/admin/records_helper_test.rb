require 'test_helper'

module Admin
  class RecordsHelperTest < ActionView::TestCase
    include Admin::RecordsHelper

    test 'an abbreviation hides the short mark from screen readers and reads the words instead' do
      render html: admin_abbr('+2', 'ほか2人')

      assert_select 'span[aria-hidden="true"]', text: '+2'
      assert_select 'span.sr-only', text: 'ほか2人'
      assert_select '[aria-label]', 0
    end
  end
end
