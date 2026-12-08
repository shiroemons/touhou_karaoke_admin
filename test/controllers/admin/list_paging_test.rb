# frozen_string_literal: true

require 'test_helper'

module Admin
  # 一覧の続きの出し方（ページ・連続）。出す行の範囲は URL（page・through）だけで決まり、cookie で変わるのは足もとだけ
  class ListPagingTest < ActionDispatch::IntegrationTest
    RESULTS_FRAME = { 'Turbo-Frame' => 'admin-results' }.freeze
    CONTINUATION = { 'X-Admin-List-Continuation' => 'true' }.freeze

    setup do
      @titles = Array.new(201) { |index| format('並びの曲 %03d', index) }
      artist = create_display_artist
      # rubocop:disable-next Rails/SkipsModelValidations
      Song.insert_all!(@titles.map { |title| { title:, url: "https://example.com/songs/#{title}", karaoke_type: 'DAM', display_artist_id: artist.id } })
    end

    test 'pages are the default, and the switch keeps the page without adding to the history' do
      get admin_songs_path(sort: 'title', direction: 'asc', page: 2), headers: RESULTS_FRAME

      assert_equal @titles[50, 50], titles
      assert_select '[data-admin-pagination]', text: %r{前へ\s*2 / 5\s*次へ}
      assert_select '[data-continuous-list-target="foot"]', 0
      assert_select '[role="group"][aria-label="続きの出し方"][data-preference-cookie-value="touhou_karaoke_admin_list_paging"]' do
        assert_select 'button[aria-pressed="true"]', text: 'ページ'
        assert_select 'form[data-turbo-frame="admin-results"][data-turbo-action="replace"]', 2 do
          assert_select 'input[type="hidden"][name="page"][value="2"]', 2
          assert_select 'input[type="hidden"][name="through"]', 0
          assert_select 'button[aria-pressed="false"][data-preference-choice-param="continuous"]', text: '連続'
        end
      end
    end

    test 'a list that fits on one page has neither the switch nor a foot' do
      cookies['touhou_karaoke_admin_list_paging'] = 'continuous'

      get admin_songs_path(q: '並びの曲 000'), headers: RESULTS_FRAME

      assert_select 'tbody tr', 1
      assert_select '.view-switch, .list-foot', 0
    end

    test 'the continuous foot links to the same range plus one page' do
      cookies['touhou_karaoke_admin_list_paging'] = 'continuous'

      get admin_songs_path(q: '並びの曲', sort: 'title', direction: 'asc', through: 2), headers: RESULTS_FRAME

      assert_equal @titles.first(100), titles
      assert_select '[data-admin-pagination]', 0
      assert_select '[role="status"][data-continuous-list-target="status"]', text: ''
      assert_select '.list-foot', text: %r{100 / 201件} do
        assert_select 'a[data-continuous-list-target="more"][href=?]', admin_songs_path(q: '並びの曲', sort: 'title', direction: 'asc', page: 1, through: 3), text: '続きを読み込む'
        assert_select '[data-state="loading"][hidden], [data-state="failed"][hidden]', 2
      end
    end

    test 'a continuation returns only the rows of the last page and the next foot, and is never stored' do
      cookies['touhou_karaoke_admin_list_paging'] = 'continuous'

      get admin_songs_path(sort: 'title', direction: 'asc', page: 1, through: 5), headers: CONTINUATION

      assert_equal @titles.last(1), titles
      assert_select 'title, turbo-frame, .app-header, caption', 0
      assert_select '[data-continuous-list-target="foot"][data-announcement="201件目まで表示しました（全201件）"]', text: '最後まで読み込みました'
      assert_equal 'no-store', response.headers['Cache-Control']
    end

    # 別のタブで「ページ」に変えても、読みかけの一覧の続きは読める
    test 'a continuation does not depend on the chosen way' do
      get admin_songs_path(sort: 'title', direction: 'asc', page: 1, through: 2), headers: CONTINUATION

      assert_equal @titles[50, 50], titles
      assert_select '[data-continuous-list-target="foot"] a[data-continuous-list-target="more"]'
    end

    # 続きを読み込んだ一覧の URL を、「ページ」のときに開いた・詳細から戻った
    test 'a range shows the same rows with pages, and next goes past the range' do
      get admin_songs_path(sort: 'title', direction: 'asc', page: 2, through: 3), headers: RESULTS_FRAME

      assert_equal @titles[50, 100], titles
      assert_select 'caption', text: %r{2–3 / 5 ページ}
      assert_select '[data-admin-pagination]', text: %r{2–3 / 5} do
        assert_select 'a[rel="prev"][href=?]', admin_songs_path(sort: 'title', direction: 'asc', page: 1)
        assert_select 'a[rel="next"][href=?]', admin_songs_path(sort: 'title', direction: 'asc', page: 4)
      end
    end

    test 'the way back to the list keeps the range that was read' do
      song = Song.find_by!(title: @titles[120])
      get admin_songs_path(sort: 'title', direction: 'asc', page: 1, through: 3), headers: CONTINUATION

      get admin_song_path(song)

      assert_select 'a[href=?]', admin_songs_path(sort: 'title', direction: 'asc', page: 1, through: 3, anchor: "record-#{song.id}"), text: '一覧へ戻る'
    end

    test 'a list read from the middle offers the range before it' do
      cookies['touhou_karaoke_admin_list_paging'] = 'continuous'

      get admin_songs_path(page: 3), headers: RESULTS_FRAME

      assert_select '.list-before', text: /101件目から表示/ do
        assert_select 'a[data-admin-previous-range][href=?]:not([data-turbo-frame])', admin_songs_path(page: 1), text: '前の範囲へ'
      end
    end

    test 'a full range continues as a new page' do
      cookies['touhou_karaoke_admin_list_paging'] = 'continuous'

      with_constant(PageWindow, :MAX_PAGES, 2) { get admin_songs_path(page: 1, through: 9), headers: RESULTS_FRAME }

      assert_select 'tbody tr', 100
      assert_select '[data-continuous-list-target="more"]', 0
      assert_select '.list-foot a[data-admin-next-range][href=?]:not([data-turbo-frame])', admin_songs_path(page: 3), text: '次の範囲へ（101件目から）'
    end

    private

    def titles
      css_select('a.row-link').map { |link| link.text.strip }
    end

    def with_constant(owner, name, value)
      original = owner.const_get(name)
      owner.send(:remove_const, name)
      owner.const_set(name, value)
      yield
    ensure
      owner.send(:remove_const, name)
      owner.const_set(name, original)
    end
  end
end
