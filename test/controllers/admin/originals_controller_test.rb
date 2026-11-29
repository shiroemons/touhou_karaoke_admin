require 'test_helper'

module Admin
  class OriginalsControllerTest < ActionDispatch::IntegrationTest
    RESULTS_FRAME = { 'Turbo-Frame' => 'admin-results' }.freeze

    # --- 一覧 ---

    test 'the list shows every original on one page with no search bar, keeping the header search' do
      Prosopite.pause { 60.times { |index| create_original(title: format('全件の原作 %03d', index), series_order: 100 + index) } }

      get admin_originals_path

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'form#admin-search', 0
      assert_select '[data-controller="global-search"]'
      assert_select '[data-controller="search-input"] turbo-frame#admin-results'
      assert_select 'tr[data-admin-record]', minimum: 60
      assert_select 'a.row-link', text: '全件の原作 059'
      assert_select 'nav[aria-label="ページ送り"]', 0
    end

    test 'the tabs mark the originals and the menu keeps 原曲 as the current place' do
      get admin_originals_path

      assert_select 'nav[data-admin-list-tabs] a[aria-current="page"]', text: '原作'
      assert_select 'nav[data-admin-list-tabs] a[href=?]', admin_original_songs_path, text: '原曲'
      assert_select '[data-admin-nav] [aria-current="page"]', text: /原曲/
    end

    test 'the list stays within its query budget' do
      Prosopite.pause do
        3.times do |index|
          original = create_original(title: "予算の原作 #{index}", series_order: 200 + index)
          create_original_song(original:)
        end
      end

      assert_admin_list_query_budget(admin_originals_path)
    end

    test 'the list groups the types in their numbered order, then series order, and sorts by series order and title only' do
      create_original(title: '三番目', series_order: 303.0, original_type: 'windows')
      create_original(title: '旧作の一番目', series_order: 301.0, original_type: 'pc98')
      create_original(title: '一番目', series_order: 301.0, original_type: 'windows')
      create_original(title: '二番目', series_order: 302.0, original_type: 'windows')

      get admin_originals_path, headers: RESULTS_FRAME

      titles = css_select('a.row-link').map { |link| link.text.strip }.grep(/番目/)
      assert_equal %w[一番目 二番目 三番目 旧作の一番目], titles
      assert_select 'button[data-admin-sort]', 2
      assert_select 'button[data-admin-sort="series_order"]'
      assert_select 'button[data-admin-sort="title"]'
      # 既定の並びは種別とシリーズ順の 2 段なので、どの列にも並びの印を付けない
      assert_select 'th[aria-sort]', 0

      get admin_originals_path(sort: 'series_order', direction: 'desc'), headers: RESULTS_FRAME
      # 見出しで選んだ並びは、種別をまたいでシリーズ順だけで並べる
      titles = css_select('a.row-link').map { |link| link.text.strip }.grep(/番目/)
      assert_equal %w[三番目 二番目], titles.first(2)
      assert_equal %w[一番目 旧作の一番目].sort, titles.last(2).sort
    end

    test 'a row shows the title, short name, Japanese type badge, series order and the original song count linking to the list' do
      original = create_original(title: '東方紅魔郷', short_title: '紅', original_type: 'windows', series_order: 6.0)
      create_original_song(original:, track_number: 1)
      create_original_song(original:, track_number: 2)
      empty = create_original(title: '原曲のない作品', original_type: 'zuns_music_collection')

      get admin_originals_path, headers: RESULTS_FRAME

      assert_select "tr[data-admin-record='#{original.code}']" do
        assert_select 'a.row-link[href=?]', admin_original_path(original), text: '東方紅魔郷'
        assert_select 'td span.text-muted', text: '紅'
        assert_select '[data-admin-original-type="windows"]', text: 'Windows作品'
        assert_select 'td', text: '6.0'
        assert_select 'a[href=?]', admin_original_songs_path(filters: { original_code: original.code }), text: '2'
      end
      assert_select "tr[data-admin-record='#{empty.code}'] [data-admin-original-type]", text: "ZUN's Music Collection"
      assert_select "tr[data-admin-record='#{empty.code}'] a[href*='original_code']", 0
    end

    test 'the type condition under more conditions has six Japanese choices and narrows the list' do
      create_original(title: '旧作の原作', original_type: 'pc98')
      create_original(title: '新作の原作', original_type: 'windows')

      get admin_originals_path(filters: { original_type: 'pc98' }), headers: RESULTS_FRAME

      assert_select '[data-admin-more-filters] ul button', 6
      assert_select '[data-admin-more-filters] button[aria-pressed="true"]', text: '種別: PC-98作品'
      assert_select 'a.row-link', text: '旧作の原作'
      assert_select 'a.row-link', text: '新作の原作', count: 0
    end

    test 'a list without chips or segments shows no quick filters' do
      get admin_originals_path, headers: RESULTS_FRAME

      assert_select '[data-admin-chip], [data-admin-segment]', 0
    end

    # --- 詳細 ---

    test 'the detail page is read-only and lists the original songs in track order with their used counts' do
      original = create_original(title: '東方紅魔郷', short_title: '紅', original_type: 'windows', series_order: 6.0)
      third = create_original_song(original:, title: '三曲目', track_number: 3)
      first = create_original_song(original:, title: '一曲目', track_number: 1)
      second = create_original_song(original:, title: '二曲目', track_number: 2)
      Prosopite.pause do
        2.times { create_song.original_songs << first }
        create_song.original_songs << third
      end

      get admin_original_path(original)

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'h1', text: '東方紅魔郷'
      assert_select '[data-admin-original-type="windows"]', text: 'Windows作品'
      assert_select '[data-admin-detail-info] [data-admin-detail-code]', text: original.code
      assert_select '[data-admin-detail-original-songs="3"]' do
        titles = css_select('[data-admin-detail-original-songs] li a').map(&:text)
        assert_equal %w[一曲目 二曲目 三曲目], titles
        assert_select 'a[href=?]', admin_original_song_path(first), text: '一曲目'
        assert_select "[data-admin-original-song='#{first.code}'] [data-admin-used-count='2']"
        assert_select "[data-admin-original-song='#{second.code}'] [data-admin-used-count='0']"
        assert_select "[data-admin-original-song='#{third.code}'] [data-admin-used-count='1']"
      end
      assert_select 'a[href=?]', edit_admin_original_path(original), count: 0
      assert_select 'form[data-admin-delete-confirmation]', 0
    end

    test 'the detail page counts used songs without N+1 queries' do
      original = create_original
      Prosopite.pause do
        4.times do |index|
          create_song.original_songs << create_original_song(original:, track_number: index + 1)
        end
      end

      statements = capture_sql_statements { get admin_original_path(original) }

      assert_response :success
      assert_equal 1, statements.count { |sql| sql.include?('songs_original_songs') && sql.include?('GROUP BY') }, statements.join("\n")
    end

    test 'the detail page of an original without original songs says so' do
      original = create_original

      get admin_original_path(original)

      assert_select '[data-admin-detail-original-songs="0"]', text: /原曲はありません/
    end
  end
end
