require 'test_helper'

module Admin
  class UiHelperTest < ActionView::TestCase
    include Admin::IconsHelper
    include Admin::RecordsHelper

    test 'kind badge shows a short label and hides the dot from screen readers' do
      render html: admin_kind_badge('JOYSOUND(うたスキ)')

      assert_select '[data-admin-kind="utasuki"]', text: 'うたスキ' do
        assert_select '[aria-hidden="true"]', 1
      end
    end

    test 'unknown kinds fall back to a neutral badge with their own name' do
      render html: admin_kind_badge('その他')

      assert_select '[data-admin-kind="neutral"]', text: 'その他'
    end

    test 'status badge has a hidden icon, a label and an optional note' do
      render html: admin_status_badge('completed', note: '3件')

      assert_select '[data-admin-status="completed"]', text: '完了3件' do
        assert_select 'svg[aria-hidden="true"]'
      end
    end

    test 'queued counts as running and unknown states as pending' do
      assert_equal 'running', Badges.status('queued').tone
      assert_equal 'pending', Badges.status('something').tone
      assert_equal 'pending', Badges.status(nil).tone
    end

    test 'times and dates are shown in Japan time' do
      time = Time.utc(2026, 11, 28, 18, 30)

      render html: admin_time(time)
      assert_select 'time[datetime="2026-11-29T03:30:00+09:00"]', text: '11/29 03:30'

      render html: admin_date(time)
      assert_select 'time[datetime="2026-11-29T03:30:00+09:00"]', text: '2026-11-29'
    end

    test 'counts keep the number and the unit together' do
      render html: admin_count(1234, '曲')

      assert_equal '1,234曲', css_select('span').first.text
    end

    test 'days ago says today for the same day' do
      assert_equal '今日', admin_days_ago(0)
      assert_equal '3日前', admin_days_ago(3)
    end

    test 'menu items on the new layout open with Turbo and unknown ones do not' do
      Admin::Navigation.items.each { |item| assert_equal({}, admin_nav_turbo_data(item.key), item.key) }
      assert_equal({ turbo: false }, admin_nav_turbo_data(:unknown))
    end
  end
end
