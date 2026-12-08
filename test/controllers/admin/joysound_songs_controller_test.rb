require 'test_helper'

module Admin
  class JoysoundSongsControllerTest < ActionDispatch::IntegrationTest
    RESULTS_FRAME = { 'Turbo-Frame' => 'admin-results' }.freeze

    # --- 一覧 ---

    test 'the list is on the new layout with its own search bar and a results frame' do
      create_joysound_song(display_title: '一覧の候補')

      get admin_joysound_songs_path

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      # 表示タイトルにはアーティスト名も入るので、アーティスト名でも当たる
      assert_select 'input[type="search"][placeholder=?]', 'タイトル・アーティスト'
      assert_select '[data-admin-nav] [aria-current="page"]', text: /JOYSOUND候補/
      assert_select 'turbo-frame#admin-results[target="_top"]' do
        assert_select 'table caption', text: /JOYSOUND候補の一覧/
        assert_select 'a.row-link', text: '一覧の候補'
      end
    end

    test 'a results frame request renders only the frame' do
      create_joysound_song(display_title: '枠だけの候補')

      get admin_joysound_songs_path(q: '枠だけ'), headers: RESULTS_FRAME

      assert_response :success
      assert_select '.app-sidebar, .app-header, form#admin-search', 0
      assert_select 'a.row-link', text: '枠だけの候補'
    end

    test 'the list stays within its query budget' do
      Prosopite.pause do
        3.times do |index|
          joysound_song = create_joysound_song(display_title: "予算の候補 #{index}", home_karaoke_enabled: index.zero?)
          create_song(display_artist: joysound_artist, url: joysound_song.url) if index.zero?
        end
      end

      assert_admin_list_query_budget(admin_joysound_songs_path, frame_path: admin_joysound_songs_path(q: '予算'))
    end

    test 'a row shows the title with its services, a check linking to the song and the date' do
      joysound_song = create_joysound_song(display_title: '登録済みの候補', home_karaoke_enabled: true, smartphone_service_enabled: true)
      song = create_song(display_artist: joysound_artist, url: joysound_song.url)

      get admin_joysound_songs_path, headers: RESULTS_FRAME

      assert_select "tr[data-admin-record='#{joysound_song.id}']" do
        assert_select 'a.row-link[href=?]', admin_joysound_song_path(joysound_song), text: '登録済みの候補'
        assert_select 'a[data-admin-registered][href=?]', admin_song_path(song), text: /\A登録済み/
        assert_select 'a[data-admin-registered] .sr-only', text: '（配信曲を見る）'
        assert_select '[data-admin-unregistered]', 0
        assert_select '[data-admin-services] .badge', count: 2
        assert_select '[data-admin-services]', text: /家庭用/
        assert_select '[data-admin-services]', text: /スマホ/
        assert_select 'time[datetime]'
      end
    end

    test 'an unregistered row shows the badge and a song of another service does not count as registered' do
      joysound_song = create_joysound_song(display_title: '未登録の候補', smartphone_service_enabled: true)
      create_song(display_artist: create_display_artist(karaoke_type: 'DAM'), url: joysound_song.url)

      get admin_joysound_songs_path, headers: RESULTS_FRAME

      assert_select "tr[data-admin-record='#{joysound_song.id}']" do
        assert_select '[data-admin-unregistered]', text: '未登録'
        assert_select 'a[data-admin-registered]', 0
        assert_select '[data-admin-services] .badge', count: 1
        assert_select '[data-admin-services]', text: /スマホ/
        assert_select '[data-admin-services]', text: /家庭用/, count: 0
      end
    end

    # 対応サービスがある候補はごく一部なので、列にはせずタイトルの下にバッジで出す。対応なしは何も出さない
    test 'a candidate with no service shows nothing for services, and there is no services column' do
      joysound_song = create_joysound_song(display_title: '対応なしの候補')

      get admin_joysound_songs_path, headers: RESULTS_FRAME

      assert_select "tr[data-admin-record='#{joysound_song.id}'] [data-admin-services]", 0
      assert_select 'th', text: '対応サービス', count: 0
    end

    test 'the unregistered chip toggles' do
      create_joysound_song(display_title: '未登録甲')
      registered = create_joysound_song(display_title: '登録済み乙')
      create_song(display_artist: joysound_artist, url: registered.url)

      get admin_joysound_songs_path, headers: RESULTS_FRAME
      assert_select 'button[aria-pressed="false"][data-admin-chip="未登録"]'

      get admin_joysound_songs_path(filters: { song_registration: 'unregistered' }), headers: RESULTS_FRAME
      assert_select 'button[aria-pressed="true"][data-admin-chip="未登録"]'
      assert_select 'a.row-link', text: '未登録甲'
      assert_select 'a.row-link', text: '登録済み乙', count: 0
    end

    test 'the home karaoke chip narrows to candidates for home karaoke' do
      create_joysound_song(display_title: '家庭用の候補', home_karaoke_enabled: true)
      create_joysound_song(display_title: 'スマホだけの候補', smartphone_service_enabled: true)

      get admin_joysound_songs_path, headers: RESULTS_FRAME
      assert_select 'button[aria-pressed="false"][data-admin-chip="家庭用対応"]'

      get admin_joysound_songs_path(filters: { service_enabled: 'home_karaoke' }), headers: RESULTS_FRAME
      assert_select 'button[aria-pressed="true"][data-admin-chip="家庭用対応"]'
      assert_select 'a.row-link', text: '家庭用の候補'
      assert_select 'a.row-link', text: 'スマホだけの候補', count: 0
    end

    test 'the more conditions filter by the other service combinations' do
      create_joysound_song(display_title: '家庭用のみ', home_karaoke_enabled: true)
      create_joysound_song(display_title: 'スマホのみ', smartphone_service_enabled: true)
      create_joysound_song(display_title: '両方有効', home_karaoke_enabled: true, smartphone_service_enabled: true)
      create_joysound_song(display_title: 'どちらも無効')

      get admin_joysound_songs_path(filters: { service_enabled: 'smartphone' }), headers: RESULTS_FRAME
      assert_equal %w[スマホのみ 両方有効].sort, row_titles.sort
      # チップ（家庭用対応）と同じ条件の別の値なので、どのチップも押されない。外せる条件として見せる
      assert_select 'button[data-admin-chip="家庭用対応"][aria-pressed="false"]'
      assert_select 'button[data-admin-active-condition="対応サービス: スマートフォン"]'

      get admin_joysound_songs_path(filters: { service_enabled: 'home_karaoke' }), headers: RESULTS_FRAME
      assert_select 'button[data-admin-chip="家庭用対応"][aria-pressed="true"]'
      assert_select 'button[data-admin-active-condition]', 0

      get admin_joysound_songs_path(filters: { service_enabled: 'both' }), headers: RESULTS_FRAME
      assert_equal %w[両方有効], row_titles

      get admin_joysound_songs_path(filters: { service_enabled: 'none' }), headers: RESULTS_FRAME
      assert_equal %w[どちらも無効], row_titles
    end

    test 'a search matches the display title' do
      create_joysound_song(display_title: '赤より紅い夢／上海アリス')
      create_joysound_song(display_title: '別の曲／誰か')

      get admin_joysound_songs_path(q: '紅い'), headers: RESULTS_FRAME

      assert_equal %w[赤より紅い夢／上海アリス], row_titles
    end

    test 'the list is newest first and sorts by title and date only' do
      create_joysound_song(display_title: '古い', created_at: 3.days.ago)
      create_joysound_song(display_title: '新しい', created_at: 1.day.ago)

      get admin_joysound_songs_path, headers: RESULTS_FRAME

      assert_equal %w[新しい 古い], row_titles
      assert_select 'button[data-admin-sort]', 2
      assert_select 'button[data-admin-sort="display_title"]'
      assert_select 'button[data-admin-sort="created_at"]'
    end

    test 'the list offers no add button because candidates are fetched' do
      get admin_joysound_songs_path

      assert_select 'a[data-admin-new-link]', 0
    end

    # --- 詳細 ---

    test 'the detail page shows the heading, the URL, the services and the registered song' do
      joysound_song = create_joysound_song(display_title: '詳細の候補', url: 'https://example.com/joysound/detail', home_karaoke_enabled: true)
      song = create_song(display_artist: joysound_artist, title: '配信曲の名前', url: joysound_song.url)

      get admin_joysound_song_path(joysound_song)

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'h1', text: '詳細の候補'
      assert_select 'a[href=?][target="_blank"]', 'https://example.com/joysound/detail'
      # 「・」の前に空白を入れない
      assert_select '[data-admin-detail-services]', text: '家庭用: あり・スマホ: なし'
      assert_select '[data-admin-detail-registration="registered"] a[href=?]', admin_song_path(song)
      assert_select '[data-admin-detail-registration="registered"]', text: /登録済み/
    end

    test 'the detail page marks an unregistered candidate with the note about the Touhou check' do
      joysound_song = create_joysound_song

      get admin_joysound_song_path(joysound_song)

      assert_select '[data-admin-detail-registration="unregistered"]', text: /未登録.*東方判定で対象外/m
    end

    # --- 操作（外部サイトには触らない） ---

    test 'the operation page for adding a candidate by URL has a required input' do
      get operation_admin_joysound_songs_path(operation: 'fetch_joysound_detail')

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'h1', text: 'JOYSOUND楽曲URLから候補を追加'
      assert_select 'input[name="operation_fields[joysound_url]"][required]'
    end

    test 'the operations menu lists both operations' do
      get admin_joysound_songs_path

      assert_select '[data-admin-operations-menu]' do
        assert_select 'a[data-admin-operation-link="fetch_joysound_touhou_songs"]'
        assert_select 'a[data-admin-operation-link="fetch_joysound_detail"]'
      end
    end

    test 'the fetch operation calls the scraper, reports progress and returns to its page' do
      progress_id = SecureRandom.uuid
      fetch = ->(progress: nil) { progress.call(percentage: 61, status: '外部サイト取得中', label: 'JOYSOUND東方系検索結果を保存しています') }

      with_stubbed_class_method(JoysoundSong, :fetch_joysound_touhou_songs, fetch) do
        perform_enqueued_jobs do
          post operation_admin_joysound_songs_path(operation: 'fetch_joysound_touhou_songs'), params: { operation_progress_id: progress_id }
        end
      end

      assert_redirected_to operation_admin_joysound_songs_path(operation: 'fetch_joysound_touhou_songs', operation_progress_id: progress_id)
      progress = OperationProgress.read(progress_id)
      assert_equal 'completed', progress[:state]
      assert_equal 100, progress[:percentage]
    end

    test 'adding a candidate by URL passes the URL to the scraper' do
      captured_url = nil
      url = "#{Constants::Karaoke::Joysound::SEARCH_URL}/song/1"

      with_stubbed_class_method(JoysoundSong, :fetch_joysound_song_direct, ->(url:) { captured_url = url }) do
        perform_enqueued_jobs do
          post operation_admin_joysound_songs_path(operation: 'fetch_joysound_detail'), params: { operation_fields: { joysound_url: url } }
        end
      end

      assert_equal url, captured_url
    end

    test 'a JOYSOUND URL without a song page fails the progress instead of reporting an added candidate' do
      progress_id = SecureRandom.uuid

      with_stubbed_class_method(JoysoundSong, :fetch_joysound_song_direct, ->(url:) {}) do
        perform_enqueued_jobs do
          post operation_admin_joysound_songs_path(operation: 'fetch_joysound_detail'),
               params: { operation_progress_id: progress_id, operation_fields: { joysound_url: "#{Constants::Karaoke::Joysound::SEARCH_URL}/song/1" } }
        end
      end

      progress = OperationProgress.read(progress_id)
      assert_equal 'failed', progress[:state]
      assert_equal 'JOYSOUNDに曲のページが見つかりません。URLを確認してください。', progress[:detail]
    end

    test 'a URL that is not JOYSOUND fails the progress without reaching the scraper' do
      progress_id = SecureRandom.uuid

      perform_enqueued_jobs do
        post operation_admin_joysound_songs_path(operation: 'fetch_joysound_detail'),
             params: { operation_progress_id: progress_id, operation_fields: { joysound_url: 'https://example.com/not-joysound' } }
      end

      progress = OperationProgress.read(progress_id)
      assert_equal 'failed', progress[:state]
      assert_equal 'JOYSOUNDの楽曲URLではありません。', progress[:detail]
    end

    private

    def row_titles
      css_select('a.row-link').map { |link| link.text.strip }
    end

    # 外部サイトに触るクラスメソッドを差し替える
    def with_stubbed_class_method(klass, method_name, replacement)
      original = klass.method(method_name)
      klass.define_singleton_method(method_name, &replacement)
      yield
    ensure
      klass.define_singleton_method(method_name) { |*args, **kwargs, &block| original.call(*args, **kwargs, &block) }
    end

    def joysound_artist
      @joysound_artist ||= create_display_artist(karaoke_type: 'JOYSOUND')
    end

    def create_joysound_song(**attributes)
      JoysoundSong.create!({ display_title: "候補 #{SecureRandom.hex(4)}", url: "https://example.com/joysound/#{SecureRandom.hex(8)}" }.merge(attributes))
    end
  end
end
