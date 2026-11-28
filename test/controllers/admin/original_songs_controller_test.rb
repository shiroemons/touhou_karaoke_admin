require 'test_helper'

module Admin
  class OriginalSongsControllerTest < ActionDispatch::IntegrationTest
    RESULTS_FRAME = { 'Turbo-Frame' => 'admin-results' }.freeze

    # --- 一覧 ---

    test 'the list is on the new layout with its own search bar and a results frame' do
      create_original_song(title: '一覧の原曲')

      get admin_original_songs_path

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'input[type="search"][placeholder=?]', '原曲名'
      assert_select 'turbo-frame#admin-results[target="_top"]' do
        assert_select 'table caption', text: /原曲の一覧/
        assert_select 'a.row-link', text: '一覧の原曲'
      end
    end

    test 'the tabs mark the original songs and the menu keeps 原曲 as the current place' do
      get admin_original_songs_path

      assert_select 'nav[data-admin-list-tabs] a[aria-current="page"]', text: '原曲'
      assert_select 'nav[data-admin-list-tabs] a[href=?]', admin_originals_path, text: '原作'
      assert_select '[data-admin-nav] [aria-current="page"]', text: /原曲/
    end

    test 'a results frame request renders only the frame' do
      create_original_song(title: '枠だけの原曲')

      get admin_original_songs_path(q: '枠だけ'), headers: RESULTS_FRAME

      assert_response :success
      assert_select '.app-sidebar, .app-header, form#admin-search', 0
      assert_select 'a.row-link', text: '枠だけの原曲'
    end

    test 'the list stays within its query budget' do
      Prosopite.pause do
        3.times do |index|
          original_song = create_original_song(title: "予算の原曲 #{index}", track_number: index + 1)
          create_song.original_songs << original_song
        end
      end

      assert_admin_list_query_budget(admin_original_songs_path, frame_path: admin_original_songs_path(q: '予算'))
    end

    test 'a row shows the title with the original short name, the used count linking to songs, and the track number' do
      original = create_original(short_title: '紅')
      original_song = create_original_song(original:, title: '赤より紅い夢', track_number: 3, composer: '上海アリス幻樂団')
      unused = create_original_song(original:, title: '使われない曲', track_number: 4)
      Prosopite.pause { 2.times { create_song.original_songs << original_song } }

      get admin_original_songs_path, headers: RESULTS_FRAME

      assert_select "tr[data-admin-record='#{original_song.code}']" do
        assert_select 'a.row-link[href=?]', admin_original_song_path(original_song), text: '赤より紅い夢'
        assert_select '[data-admin-original-short-title]', text: '紅'
        assert_select 'a[href=?]', admin_songs_path(filters: { original_song_code: original_song.code }), text: '2'
        assert_select 'td', text: '3'
        assert_select 'td', text: '上海アリス幻樂団'
      end
      # 使われていない原曲の 0 はリンクにしない
      assert_select "tr[data-admin-record='#{unused.code}'] a[href*='original_song_code']", 0
      assert_select "tr[data-admin-record='#{unused.code}'] td .tabular-nums", text: '0'
    end

    test 'the list is ordered by code and sorts by code and title only' do
      original = create_original
      create_original_song(original:, code: 'zz-03', title: 'い')
      create_original_song(original:, code: 'zz-01', title: 'ろ')
      create_original_song(original:, code: 'zz-02', title: 'あ')

      get admin_original_songs_path(q: '', filters: {}), headers: RESULTS_FRAME

      codes = css_select('tr[data-admin-record]').pluck('data-admin-record').grep(/\Azz-/)
      assert_equal %w[zz-01 zz-02 zz-03], codes
      assert_select 'button[data-admin-sort]', 2
      assert_select 'button[data-admin-sort="code"]'
      assert_select 'button[data-admin-sort="title"]'
    end

    test 'the unused chip lists only original songs without songs, and toggles' do
      used = create_original_song(title: '使われている原曲')
      create_song.original_songs << used
      create_original_song(title: '使われていない原曲')

      get admin_original_songs_path, headers: RESULTS_FRAME
      assert_select 'button[aria-pressed="false"][data-admin-chip="使われていない"]'

      get admin_original_songs_path(filters: { songs: 'blank' }), headers: RESULTS_FRAME
      assert_select 'button[aria-pressed="true"][data-admin-chip="使われていない"]'
      assert_select 'a.row-link', text: '使われていない原曲'
      assert_select 'a.row-link', text: '使われている原曲', count: 0
      # チップで見えるので外せる条件には重ねない
      assert_select '[data-admin-active-condition]', 0
    end

    test 'the duplicate flag condition is under more conditions' do
      create_original_song(title: '重複する原曲', is_duplicate: true)
      create_original_song(title: '重複しない原曲')

      get admin_original_songs_path(filters: { is_duplicate: 'true_value' }), headers: RESULTS_FRAME

      assert_select '[data-admin-more-filters] button[aria-pressed="true"]', text: '重複フラグ: 重複のみ'
      assert_select '[data-admin-active-condition="重複フラグ: 重複のみ"]', 1
      assert_select 'a.row-link', text: '重複する原曲'
      assert_select 'a.row-link', text: '重複しない原曲', count: 0
    end

    test 'an original code narrows the list and the removable condition names the original' do
      original = create_original(short_title: '妖')
      create_original_song(original:, title: '妖の原曲')
      create_original_song(title: '別の作品の原曲')

      get admin_original_songs_path(filters: { original_code: original.code }), headers: RESULTS_FRAME

      assert_select 'a.row-link', text: '妖の原曲'
      assert_select 'a.row-link', text: '別の作品の原曲', count: 0
      assert_select '[data-admin-active-condition="原作: 妖"]'

      # 形の合わない値は捨てる（全件に戻る）
      get admin_original_songs_path(filters: { original_code: "x'; DROP" }), headers: RESULTS_FRAME
      assert_select 'a.row-link', text: '別の作品の原曲'
      assert_select '[data-admin-active-condition]', 0
    end

    test 'the original type filter uses the Japanese names without numbers' do
      create_original_song(original: create_original(original_type: 'pc98'), title: '旧作の原曲')
      create_original_song(title: '新作の原曲')

      get admin_original_songs_path(filters: { original_type: 'pc98' }), headers: RESULTS_FRAME

      assert_select '[data-admin-active-condition="原作種別: PC-98作品"]'
      assert_select 'a.row-link', text: '旧作の原曲'
      assert_select 'a.row-link', text: '新作の原曲', count: 0
    end

    test 'a search matches the title' do
      create_original_song(title: '検索で当たる原曲')
      create_original_song(title: '当たらない曲')

      get admin_original_songs_path(q: '検索で当たる'), headers: RESULTS_FRAME

      assert_select 'a.row-link', count: 1, text: '検索で当たる原曲'
      assert_select '[data-admin-list-count="1"]'
    end

    # --- 詳細 ---

    test 'the detail page is read-only and shows the heading, info and the songs using it' do
      original = create_original(title: '東方紅魔郷', short_title: '紅')
      original_song = create_original_song(original:, title: '詳細の原曲', composer: 'ZUN', track_number: 5)
      songs = Prosopite.pause { Array.new(6) { |index| create_song(title: "使う曲 #{index}", created_at: (10 - index).days.ago) } }
      songs.each { |song| song.original_songs << original_song }

      get admin_original_song_path(original_song)

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'h1', text: '詳細の原曲'
      assert_select '[data-admin-original-short-title]', text: '紅'
      assert_select '[data-admin-composer]', text: 'ZUN'
      assert_select '[data-admin-detail-info]' do
        assert_select '[data-admin-detail-code]', text: original_song.code
        assert_select 'a[href=?]', admin_original_path(original), text: '東方紅魔郷'
        assert_select '[data-admin-detail-duplicate="false"]', text: 'なし'
      end
      assert_select '[data-admin-detail-songs="6"]' do
        assert_select 'a[href=?]', admin_songs_path(filters: { original_song_code: original_song.code }), text: /配信曲で見る（6 曲）/
        assert_select 'li', 5
        assert_select 'a[href=?]', admin_song_path(songs.last)
        assert_select 'a[href=?]', admin_song_path(songs.first), count: 0
      end
      assert_select 'a[href=?]', edit_admin_original_song_path(original_song), count: 0
      assert_select 'form[data-admin-delete-confirmation]', 0
    end

    test 'the detail page of an unused original song says so' do
      original_song = create_original_song(is_duplicate: true)

      get admin_original_song_path(original_song)

      assert_select '[data-admin-detail-songs="0"]', text: /使っている配信曲はありません/
      assert_select 'a[href*="original_song_code"]', 0
      assert_select '[data-admin-detail-duplicate="true"]', text: 'あり'
    end
  end
end
