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

    # バッジの色は CSS の .tone-* が決める。名前だけ足して CSS を書き忘れると、色のないバッジになる
    test 'every badge tone has its color in the stylesheet' do
      css = Rails.root.join('app/assets/stylesheets/admin_next/components.css').read
      tones = (Badges::KINDS.values + Badges::STATUSES.values).map(&:tone) + [Badges.kind('その他').tone]

      tones.uniq.each { |tone| assert_match(/\.tone-#{tone}\b[^{]*\{[^}]*--tone:/, css, "tone-#{tone} がない") }
    end

    test 'times and dates are shown in Japan time' do
      time = Time.utc(2026, 11, 28, 18, 30)

      travel_to Time.utc(2026, 12, 1) do
        render html: admin_time(time)
        assert_select 'time[datetime="2026-11-29T03:30:00+09:00"]', text: '11/29 03:30'
      end

      # 今年でなければ年を付ける
      travel_to Time.utc(2027, 1, 5) do
        render html: admin_time(time)
        assert_select 'time', text: '2026/11/29 03:30'
      end

      render html: admin_date(time)
      assert_select 'time[datetime="2026-11-29T03:30:00+09:00"]', text: '2026-11-29'
    end

    # 外へのリンクは http・https のときだけ。javascript: などは押せる形にしない
    test 'external links are made only for http and https' do
      render html: admin_external_link('https://www.joysound.com/web/search/song/1')
      assert_select 'a[href="https://www.joysound.com/web/search/song/1"][target="_blank"][rel="noopener"]'

      render html: admin_external_link('javascript:alert(1)')
      assert_select 'a', false
      assert_includes rendered, 'javascript:alert(1)'
    end

    test 'counts keep the number and the unit together' do
      render html: admin_count(1234, '曲')

      assert_equal '1,234曲', css_select('span').first.text
    end

    test 'days ago says today for the same day' do
      assert_equal '今日', admin_days_ago(0)
      assert_equal '3日前', admin_days_ago(3)
    end
  end
end
