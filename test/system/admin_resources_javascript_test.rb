# frozen_string_literal: true

require 'application_system_test_case'

class AdminResourcesJavascriptTest < ApplicationSystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [1400, 900]

  setup do
    artist = create_display_artist(name: 'System JS Artist')
    @song = create_song(display_artist: artist, title: 'System JS Karaoke Song')
    @dam_artist = create_display_artist(karaoke_type: 'DAM', name: 'System JS DAM Artist')
    @dam_song = DamSong.create!(display_artist: @dam_artist, title: 'System JS DAM Candidate', url: "#{Constants::Karaoke::Dam::SONG_URL}existing")
  end

  test 'async operation modal validates required input starts progress and completes' do
    visit operation_admin_dam_songs_path(operation: 'fetch_dam_song')

    assert_selector '[data-admin-operation-submit][disabled]'
    fill_in 'DAM楽曲URL', with: "#{Constants::Karaoke::Dam::SONG_URL}123456"
    assert_no_selector '[data-admin-operation-submit][disabled]'

    progress_id = find("input[name='operation_progress_id']", visible: :hidden).value
    find('[data-admin-operation-submit]').click

    assert_selector '[data-admin-operation-progress][hidden]', visible: :hidden
    assert_text '指定URLからDAM候補を追加します。実行しますか？'
    find('[data-admin-operation-confirm]').click

    assert_selector '[data-admin-operation-progress]:not([hidden])'
    assert_selector '[data-admin-operation-progress-status]', text: /確認中|待機中|外部サイト取得中/

    Admin::OperationProgress.complete!(progress_id, label: 'DAM候補を追加しました', detail: '処理が完了しました')

    assert_selector '[data-admin-operation-progress-status]', text: '完了', wait: 3
    assert_selector '[data-admin-operation-progress-percent]', text: '100%'
  end

  # 旧画面の一覧は、並べ替えると表の部分だけを読み直す。読み直したあとも並べ替えのリンクが効く
  test 'sort links work after async index replacement' do
    visit admin_display_artists_path(view_mode: 'paginated')

    find('.admin-sort-link .admin-sort-label', exact_text: 'アーティスト名').click
    assert_selector '.admin-sort-link-active .admin-sort-label', exact_text: 'アーティスト名'

    find('.admin-sort-link .admin-sort-label', exact_text: 'アーティスト名読み').click
    assert_selector '.admin-sort-link-active .admin-sort-label', exact_text: 'アーティスト名読み'
  end

  test 'filter disclosure stays open when a selection returns to the default' do
    visit admin_display_artists_path

    find('[data-admin-filter-disclosure] summary').click
    assert_selector '[data-admin-filter-disclosure][open]'

    find('label[for="filters_karaoke_type_dam"]').click
    assert_selector '[data-admin-filter-disclosure][open]'
    assert_equal 'open', find('input#admin-filter-panel-state', visible: :all).value

    find('label[for="filters_karaoke_type_all"]').click
    assert_selector '[data-admin-filter-disclosure][open]'
    assert find('#filters_karaoke_type_all', visible: :all).checked?
    assert_no_selector '.admin-filter-active-count'
  end
end
