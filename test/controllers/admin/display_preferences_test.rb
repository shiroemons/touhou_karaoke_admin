# frozen_string_literal: true

require 'test_helper'

module Admin
  # 画面の好み（cookie）と、それを選ぶ部品。書くのは JS なので、ここではサーバーの読み方と出し方を見る
  class DisplayPreferencesTest < ActionDispatch::IntegrationTest
    test 'the page width is centered by default and the switch carries what the script needs' do
      get admin_songs_path

      assert_select 'main#admin-main[data-page-width="center"]'
      assert_select '.page-width-switch[role="group"][aria-label="ページの幅"][data-controller="preference"]' \
                    '[data-preference-cookie-value="touhou_karaoke_admin_page_width"][data-preference-choice-value="center"]' do
        assert_select 'button[type="button"][aria-pressed="true"][data-preference-choice-param="center"]', text: '中央'
        assert_select 'button[type="button"][aria-pressed="false"][data-preference-choice-param="full"]', text: '全幅'
      end
    end

    test 'the chosen page width is used on every page that follows it' do
      song = create_song
      cookies['touhou_karaoke_admin_page_width'] = 'full'

      [admin_songs_path, admin_song_path(song), new_admin_circle_path, admin_karaoke_song_bulk_edit_path].each do |path|
        # 別々のリクエストのメニューの同じ問い合わせを、Prosopite は N+1 と見なす（1 リクエストの中の N+1 ではない）
        Prosopite.pause { get path }

        assert_select 'main[data-page-width="full"]', 1, path
        assert_select '.page-width-switch button[aria-pressed="true"]', { text: '全幅' }, path
      end
    end

    test 'an unknown value falls back to the default' do
      cookies['touhou_karaoke_admin_page_width'] = '"><script>'

      get admin_songs_path

      assert_select 'main[data-page-width="center"]'
    end

    test 'pages with a fixed width ignore the choice and have no switch' do
      cookies['touhou_karaoke_admin_page_width'] = 'full'

      { admin_root_path => 'center', admin_workflow_path => 'center', admin_karaoke_song_delivery_url_bulk_edit_path => 'full' }.each do |path, width|
        Prosopite.pause { get path }

        assert_select "main[data-page-width=\"#{width}\"]", 1, path
        assert_select '.page-width-switch', 0, path
      end
    end

    test 'the theme follows the system by default and every page has the menu' do
      [admin_root_path, admin_songs_path, admin_karaoke_song_bulk_edit_path].each do |path|
        Prosopite.pause { get path }

        assert_select 'html[data-color-scheme="system"]', 1, path
        assert_select 'details[data-admin-theme-menu][data-preference-cookie-value="touhou_karaoke_admin_color_scheme"]' \
                      '[data-preference-selector-value="html"][data-preference-attribute-value="data-color-scheme"]', 1, path do
          assert_select 'summary[aria-label="テーマ"]'
          assert_select '[role="group"] button', 3
          assert_select 'button[aria-pressed="true"][data-preference-choice-param="system"]', text: 'OSに合わせる'
        end
      end
    end

    test 'the chosen theme is on the page from the start, and an unknown one follows the system' do
      { 'dark' => 'dark', 'light' => 'light', 'sepia' => 'system' }.each do |stored, theme|
        cookies['touhou_karaoke_admin_color_scheme'] = stored
        Prosopite.pause { get admin_songs_path }

        assert_select "html[data-color-scheme=\"#{theme}\"]", 1, stored
        assert_select "[data-admin-theme-menu] button[aria-pressed=\"true\"][data-preference-choice-param=\"#{theme}\"]", 1, stored
      end
    end
  end
end
