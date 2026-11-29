require 'test_helper'

module Admin
  class RecordsHelperTest < ActionView::TestCase
    include Admin::RecordsHelper
    include Admin::IconsHelper

    test 'an abbreviation hides the short mark from screen readers and reads the words instead' do
      render html: admin_abbr('+2', 'ほか2人')

      assert_select 'span[aria-hidden="true"]', text: '+2'
      assert_select 'span.sr-only', text: 'ほか2人'
      assert_select '[aria-label]', 0
    end

    test 'the registered mark comes with its inline-flex wrapper, and with a destination it becomes the link itself' do
      render html: admin_registered_mark

      assert_select 'span.inline-flex.whitespace-nowrap', text: '登録済み' do
        assert_select 'svg'
      end

      render html: admin_registered_mark('/admin/songs/1', destination: '配信曲')

      # 下線が文字に届くよう、リンク自身を inline-flex にする（中に包む span を作らない）
      assert_select 'a.row-action.link.inline-flex[href="/admin/songs/1"][data-admin-registered]', text: /\A登録済み/ do
        assert_select 'svg'
        assert_select 'span.sr-only', text: '（配信曲を見る）'
        assert_select 'span.inline-flex', 0
      end
      # リンクだけでは行き先が読み上げられないので、行き先は省けない
      assert_raises(ArgumentError) { admin_registered_mark('/admin/songs/1') }
    end
  end
end
