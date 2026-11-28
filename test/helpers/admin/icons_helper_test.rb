require 'test_helper'

module Admin
  class IconsHelperTest < ActionView::TestCase
    test 'an icon is a bundled Lucide SVG hidden from screen readers' do
      render html: admin_icon('pencil', class: 'text-muted')

      assert_select 'svg.admin-icon.text-muted[aria-hidden="true"][focusable="false"]'
    end

    test 'an unknown icon renders nothing' do
      assert_nil admin_icon('no-such-icon')
    end
  end
end
