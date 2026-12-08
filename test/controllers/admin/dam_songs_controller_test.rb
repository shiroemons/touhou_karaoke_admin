require 'test_helper'

module Admin
  class DamSongsControllerTest < ActionDispatch::IntegrationTest
    RESULTS_FRAME = { 'Turbo-Frame' => 'admin-results' }.freeze

    # --- 一覧 ---

    test 'the list is on the new layout with its own search bar and a results frame' do
      create_dam_song(title: '一覧の候補')

      get admin_dam_songs_path

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'input[type="search"][placeholder=?]', 'タイトル・アーティスト名'
      assert_select 'turbo-frame#admin-results[target="_top"]' do
        assert_select 'table caption', text: /DAM候補の一覧/
        assert_select 'a.row-link', text: '一覧の候補'
      end
    end

    test 'the tabs mark the DAM candidates and the menu keeps DAM候補 as the current place' do
      get admin_dam_songs_path

      assert_select 'nav[data-admin-list-tabs] a[aria-current="page"]', text: 'DAM候補'
      assert_select 'nav[data-admin-list-tabs] a[href=?]', admin_dam_artist_urls_path, text: 'DAMアーティストURL'
      assert_select '[data-admin-nav] [aria-current="page"]', text: /DAM候補/
    end

    test 'a results frame request renders only the frame' do
      create_dam_song(title: '枠だけの候補')

      get admin_dam_songs_path(q: '枠だけ'), headers: RESULTS_FRAME

      assert_response :success
      assert_select '.app-sidebar, .app-header, form#admin-search', 0
      assert_select 'a.row-link', text: '枠だけの候補'
    end

    test 'the list stays within its query budget' do
      Prosopite.pause do
        3.times do |index|
          dam_song = create_dam_song(title: "予算の候補 #{index}")
          create_song(url: dam_song.url) if index.zero?
        end
      end

      assert_admin_list_query_budget(admin_dam_songs_path, frame_path: admin_dam_songs_path(q: '予算'))
    end

    test 'a row shows the title with the artist, a check linking to the song, and the date' do
      artist = create_display_artist(name: '行のアーティスト')
      dam_song = create_dam_song(display_artist: artist, title: '登録済みの候補')
      song = create_song(display_artist: artist, url: dam_song.url)

      get admin_dam_songs_path, headers: RESULTS_FRAME

      assert_select "tr[data-admin-record='#{dam_song.id}']" do
        assert_select 'a.row-link[href=?]', admin_dam_song_path(dam_song), text: '登録済みの候補'
        assert_select '[data-admin-artist-name]', text: '行のアーティスト'
        assert_select 'a[data-admin-registered][href=?]', admin_song_path(song), text: /\A登録済み/
        assert_select 'a[data-admin-registered] .sr-only', text: '（配信曲を見る）'
        assert_select '[data-admin-unregistered]', 0
        assert_select 'time[datetime]'
      end
    end

    test 'an unregistered row shows the badge and a song of another service does not count as registered' do
      dam_song = create_dam_song(title: '未登録の候補')
      create_song(display_artist: create_display_artist(karaoke_type: 'JOYSOUND'), url: dam_song.url)

      get admin_dam_songs_path, headers: RESULTS_FRAME

      assert_select "tr[data-admin-record='#{dam_song.id}'] [data-admin-unregistered]", text: '未登録'
      assert_select "tr[data-admin-record='#{dam_song.id}'] a[data-admin-registered]", 0
    end

    test 'the unregistered chip counts and toggles' do
      create_dam_song(title: '未登録甲')
      create_dam_song(title: '未登録乙')
      registered = create_dam_song(title: '登録済み丙')
      create_song(url: registered.url)

      get admin_dam_songs_path, headers: RESULTS_FRAME
      assert_select 'button[aria-pressed="false"][data-admin-chip="未登録"]', text: /2/

      get admin_dam_songs_path(filters: { song_registration: 'unregistered' }), headers: RESULTS_FRAME
      assert_select 'button[aria-pressed="true"][data-admin-chip="未登録"]'
      assert_select 'a.row-link', text: '未登録甲'
      assert_select 'a.row-link', text: '登録済み丙', count: 0
    end

    test 'a search matches the title and the artist name' do
      create_dam_song(title: '赤より紅い夢', display_artist: create_display_artist(name: '甲のアーティスト'))
      create_dam_song(title: '別の曲', display_artist: create_display_artist(name: '上海アリス'))

      get admin_dam_songs_path(q: '紅い'), headers: RESULTS_FRAME
      assert_select 'a.row-link', count: 1, text: '赤より紅い夢'

      get admin_dam_songs_path(q: 'アリス'), headers: RESULTS_FRAME
      assert_select 'a.row-link', count: 1, text: '別の曲'
    end

    test 'the list is newest first and sorts by title and date only' do
      create_dam_song(title: '古い', created_at: 3.days.ago)
      create_dam_song(title: '新しい', created_at: 1.day.ago)

      get admin_dam_songs_path, headers: RESULTS_FRAME

      titles = css_select('a.row-link').map { |link| link.text.strip }
      assert_equal %w[新しい 古い], titles
      assert_select 'button[data-admin-sort]', 2
      assert_select 'button[data-admin-sort="title"]'
      assert_select 'button[data-admin-sort="created_at"]'
    end

    test 'the list offers no add button because candidates are fetched' do
      get admin_dam_songs_path

      assert_select 'a[data-admin-new-link]', 0
    end

    # --- 詳細 ---

    test 'the detail page shows the heading, the artist link, the URL and the registered song' do
      artist = create_display_artist(name: '詳細のアーティスト')
      dam_song = create_dam_song(display_artist: artist, title: '詳細の候補', url: 'https://example.com/dam/detail')
      song = create_song(display_artist: artist, title: '配信曲の名前', url: dam_song.url)

      get admin_dam_song_path(dam_song)

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'h1', text: '詳細の候補'
      assert_select '[data-admin-detail-artist] a[href=?]', admin_display_artist_path(artist), text: '詳細のアーティスト'
      assert_select 'a[href=?][target="_blank"]', 'https://example.com/dam/detail'
      assert_select '[data-admin-detail-registration="registered"] a[href=?]', admin_song_path(song)
      assert_select '[data-admin-detail-registration="registered"]', text: /登録済み/
    end

    test 'the detail page marks an unregistered candidate' do
      dam_song = create_dam_song

      get admin_dam_song_path(dam_song)

      assert_select '[data-admin-detail-registration="unregistered"]', text: /未登録/
    end

    # --- 操作（外部サイトには触らない） ---

    test 'the operation page for adding a candidate by URL has a required input' do
      get operation_admin_dam_songs_path(operation: 'fetch_dam_song')

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'h1', text: 'DAM楽曲URLから候補を追加'
      assert_select 'input[name="operation_fields[dam_song_url]"][required]'
    end

    test 'the operations menu lists both operations' do
      get admin_dam_songs_path

      assert_select '[data-admin-operations-menu]' do
        assert_select 'a[data-admin-operation-link="fetch_dam_touhou_songs"]'
        assert_select 'a[data-admin-operation-link="fetch_dam_song"]'
      end
    end

    test 'the fetch operation calls the scraper, reports progress and returns to its page' do
      progress_id = SecureRandom.uuid
      fetch = ->(progress: nil) { progress.call(percentage: 55, status: '外部サイト取得中', label: 'DAM検索結果を保存しています') }

      with_stubbed_class_method(DamSong, :fetch_dam_touhou_songs, fetch) do
        perform_enqueued_jobs do
          post operation_admin_dam_songs_path(operation: 'fetch_dam_touhou_songs'), params: { operation_progress_id: progress_id }
        end
      end

      assert_redirected_to operation_admin_dam_songs_path(operation: 'fetch_dam_touhou_songs', operation_progress_id: progress_id)
      progress = OperationProgress.read(progress_id)
      assert_equal 'completed', progress[:state]
      assert_equal 100, progress[:percentage]
    end

    test 'adding a candidate by URL passes the URL to the scraper' do
      captured_url = nil
      url = "#{Constants::Karaoke::Dam::SONG_URL}1234-56"

      with_stubbed_class_method(DamSong, :fetch_dam_song, ->(song_url) { captured_url = song_url }) do
        perform_enqueued_jobs do
          post operation_admin_dam_songs_path(operation: 'fetch_dam_song'), params: { operation_fields: { dam_song_url: url } }
        end
      end

      assert_equal url, captured_url
    end

    test 'a DAM URL without a song page fails the progress with the reason' do
      progress_id = SecureRandom.uuid

      with_stubbed_class_method(DamSong, :fetch_dam_song, ->(_url) {}) do
        perform_enqueued_jobs do
          post operation_admin_dam_songs_path(operation: 'fetch_dam_song'),
               params: { operation_progress_id: progress_id, operation_fields: { dam_song_url: "#{Constants::Karaoke::Dam::SONG_URL}1234-56" } }
        end
      end

      progress = OperationProgress.read(progress_id)
      assert_equal ['failed', 'DAMに曲のページが見つかりません。配信が終わったか、URLが間違っています。'], progress.values_at(:state, :detail)
    end

    test 'a URL that is not DAM fails the progress without reaching the scraper' do
      progress_id = SecureRandom.uuid

      perform_enqueued_jobs do
        post operation_admin_dam_songs_path(operation: 'fetch_dam_song'),
             params: { operation_progress_id: progress_id, operation_fields: { dam_song_url: 'https://example.com/not-dam' } }
      end

      progress = OperationProgress.read(progress_id)
      assert_equal 'failed', progress[:state]
      assert_equal 'DAMの楽曲URLではありません。', progress[:detail]
    end

    private

    # 外部サイトに触るクラスメソッドを差し替える
    def with_stubbed_class_method(klass, method_name, replacement)
      original = klass.method(method_name)
      klass.define_singleton_method(method_name, &replacement)
      yield
    ensure
      klass.define_singleton_method(method_name) { |*args, **kwargs, &block| original.call(*args, **kwargs, &block) }
    end

    def create_dam_song(display_artist: create_display_artist, **attributes)
      DamSong.create!({ display_artist:, title: "候補 #{SecureRandom.hex(4)}", url: "https://example.com/dam/#{SecureRandom.hex(8)}" }.merge(attributes))
    end
  end
end
