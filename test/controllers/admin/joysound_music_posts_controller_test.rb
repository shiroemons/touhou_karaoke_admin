require 'test_helper'

module Admin
  class JoysoundMusicPostsControllerTest < ActionDispatch::IntegrationTest
    RESULTS_FRAME = { 'Turbo-Frame' => 'admin-results' }.freeze
    TODAY = Date.new(2026, 11, 29)

    setup do
      # 期限の判定は日本時間の今日で数えるので、日付を固定する
      travel_to Time.find_zone!('Asia/Tokyo').local(2026, 11, 29, 12)
    end

    teardown { travel_back }

    # --- 一覧 ---

    test 'the list is on the new layout with its own search bar, the monthly chart and a results frame' do
      create_music_post(title: '一覧のポスト', delivery_deadline_on: TODAY + 45)

      get admin_joysound_music_posts_path

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'input[type="search"][placeholder=?]', 'タイトル・アーティスト'
      assert_select '[data-admin-nav] [aria-current="page"]', text: /ミュージックポスト/
      assert_select 'section[data-admin-deadline-months="1"]'
      assert_select 'turbo-frame#admin-results[target="_top"]' do
        assert_select 'table caption', text: /ミュージックポストの一覧/
        assert_select 'a.row-link', text: '一覧のポスト'
      end
    end

    test 'a results frame request renders only the frame' do
      create_music_post(title: '枠だけのポスト')

      get admin_joysound_music_posts_path(q: '枠だけ'), headers: RESULTS_FRAME

      assert_response :success
      assert_select '.app-sidebar, .app-header, form#admin-search, [data-admin-deadline-months]', 0
      assert_select 'a.row-link', text: '枠だけのポスト'
    end

    test 'the list stays within its query budget' do
      Prosopite.pause do
        3.times do |index|
          post = create_music_post(title: "予算のポスト #{index}", joysound_url: "https://example.com/joysound/budget-#{index}", delivery_deadline_on: TODAY + index)
          create_song(display_artist: utasuki_artist, karaoke_type: 'JOYSOUND(うたスキ)', url: post.joysound_url) if index.zero?
        end
      end

      assert_admin_list_query_budget(admin_joysound_music_posts_path, frame_path: admin_joysound_music_posts_path(q: '予算'))
    end

    test 'the remaining badge says what it means and its tone follows the deadline' do
      expired = create_music_post(title: '期限切れ', delivery_deadline_on: TODAY - 3)
      today = create_music_post(title: '今日まで', delivery_deadline_on: TODAY)
      soon = create_music_post(title: '三十日', delivery_deadline_on: TODAY + 30)
      later = create_music_post(title: '三十一日', delivery_deadline_on: TODAY + 31)

      get admin_joysound_music_posts_path, headers: RESULTS_FRAME

      assert_select "tr[data-admin-record='#{expired.id}'] [data-admin-remaining='expired'].tone-failed", text: '期限切れ（3日経過）'
      assert_select "tr[data-admin-record='#{today.id}'] [data-admin-remaining='soon'].tone-partial", text: '今日まで'
      assert_select "tr[data-admin-record='#{soon.id}'] [data-admin-remaining='soon'].tone-partial", text: 'あと30日'
      assert_select "tr[data-admin-record='#{later.id}'] [data-admin-remaining='later'].tone-pending", text: 'あと31日'
    end

    test 'a row shows the title with the artist, the deadline date and the song state' do
      registered = create_music_post(title: '登録済みのポスト', artist: '登録アーティスト', joysound_url: 'https://example.com/joysound/registered', delivery_deadline_on: Date.new(2026, 12, 25))
      song = create_song(display_artist: utasuki_artist, karaoke_type: 'JOYSOUND(うたスキ)', url: registered.joysound_url)

      get admin_joysound_music_posts_path, headers: RESULTS_FRAME

      assert_select "tr[data-admin-record='#{registered.id}']" do
        assert_select 'a.row-link[href=?]', admin_joysound_music_post_path(registered), text: '登録済みのポスト'
        assert_select '[data-admin-artist]', text: '登録アーティスト'
        assert_select 'time[datetime="2026-12-25"]', text: '2026-12-25'
        assert_select 'a[data-admin-registered][href=?]', admin_song_path(song), text: /\A登録済み/
        assert_select 'a[data-admin-registered] .sr-only', text: '（配信曲を見る）'
      end
    end

    test 'the three song states are told apart: registered, unregistered and no JOYSOUND URL' do
      unregistered = create_music_post(title: '未登録のポスト', joysound_url: 'https://example.com/joysound/unregistered')
      no_url = create_music_post(title: 'URLなしのポスト', joysound_url: '')
      # 別のサービスの配信曲は登録済みに数えない
      create_song(display_artist: create_display_artist(karaoke_type: 'DAM'), url: unregistered.joysound_url)

      get admin_joysound_music_posts_path, headers: RESULTS_FRAME

      assert_select "tr[data-admin-record='#{unregistered.id}'] [data-admin-unregistered]", text: '未登録'
      assert_select "tr[data-admin-record='#{unregistered.id}'] a[data-admin-registered]", 0
      assert_select "tr[data-admin-record='#{no_url.id}'] [data-admin-missing-url]", text: 'URLなし'
      assert_select "tr[data-admin-record='#{no_url.id}'] [data-admin-unregistered]", 0
    end

    test 'the list is in deadline order with the nearest first, and sorts by deadline and title only' do
      create_music_post(title: '遠い', delivery_deadline_on: TODAY + 100)
      create_music_post(title: '切れた', delivery_deadline_on: TODAY - 10)
      create_music_post(title: '近い', delivery_deadline_on: TODAY + 5)

      get admin_joysound_music_posts_path, headers: RESULTS_FRAME

      assert_equal %w[切れた 近い 遠い], row_titles
      assert_select 'th[aria-sort="ascending"] button[data-admin-sort="delivery_deadline_on"]'
      assert_select 'button[data-admin-sort]', 2
      assert_select 'button[data-admin-sort="title"]'

      get admin_joysound_music_posts_path(sort: 'delivery_deadline_on', direction: 'desc'), headers: RESULTS_FRAME
      assert_equal %w[遠い 近い 切れた], row_titles
    end

    test 'the chips show their counts and the two deadline chips swap' do
      create_music_post(title: '切れ甲', delivery_deadline_on: TODAY - 1)
      create_music_post(title: '切れ乙', delivery_deadline_on: TODAY - 2)
      create_music_post(title: '三十日以内', delivery_deadline_on: TODAY + 10)
      create_music_post(title: '先の期限', delivery_deadline_on: TODAY + 60)

      get admin_joysound_music_posts_path, headers: RESULTS_FRAME
      assert_select 'button[data-admin-chip="期限切れ"][aria-pressed="false"] .tabular-nums', text: '2'
      assert_select 'button[data-admin-chip="30日以内"][aria-pressed="false"] .tabular-nums', text: '1'
      assert_select 'button[data-admin-chip="未登録"] .tabular-nums', text: '4'

      get admin_joysound_music_posts_path(filters: { delivery_deadline_on: 'expired' }), headers: RESULTS_FRAME
      assert_select 'button[data-admin-chip="期限切れ"][aria-pressed="true"]'
      assert_select 'button[data-admin-chip="30日以内"][aria-pressed="false"]'
      assert_equal %w[切れ乙 切れ甲], row_titles

      get admin_joysound_music_posts_path(filters: { delivery_deadline_on: 'within_30_days' }), headers: RESULTS_FRAME
      assert_select 'button[data-admin-chip="期限切れ"][aria-pressed="false"]'
      assert_select 'button[data-admin-chip="30日以内"][aria-pressed="true"]'
      assert_equal %w[三十日以内], row_titles
    end

    test 'the unregistered chip leaves out posts without a JOYSOUND URL and registered ones' do
      unregistered = create_music_post(title: '未登録甲', joysound_url: 'https://example.com/joysound/u1')
      registered = create_music_post(title: '登録済み乙', joysound_url: 'https://example.com/joysound/r1')
      create_music_post(title: 'URLなし丙', joysound_url: '')
      create_song(display_artist: utasuki_artist, karaoke_type: 'JOYSOUND(うたスキ)', url: registered.joysound_url)

      get admin_joysound_music_posts_path(filters: { song_registration: 'unregistered' }), headers: RESULTS_FRAME

      assert_select 'button[aria-pressed="true"][data-admin-chip="未登録"]'
      assert_equal [unregistered.title], row_titles
    end

    test 'the more conditions filter by the other deadline windows and by no JOYSOUND URL' do
      create_music_post(title: '三十一から九十', delivery_deadline_on: TODAY + 60, joysound_url: 'https://example.com/joysound/a')
      create_music_post(title: '九十日より先', delivery_deadline_on: TODAY + 200, joysound_url: 'https://example.com/joysound/b')
      create_music_post(title: '期限切れ', delivery_deadline_on: TODAY - 1, joysound_url: '')

      get admin_joysound_music_posts_path(filters: { delivery_deadline_on: 'days_31_to_90' }), headers: RESULTS_FRAME
      assert_equal %w[三十一から九十], row_titles
      # チップ（期限切れ・30日以内）と同じ条件の別の値なので、どのチップも押されない。外せる条件として見せる
      assert_select 'button[data-admin-chip][aria-pressed="true"]', 0
      assert_select 'button[data-admin-active-condition]', 1

      get admin_joysound_music_posts_path(filters: { delivery_deadline_on: 'over_90_days' }), headers: RESULTS_FRAME
      assert_equal %w[九十日より先], row_titles

      get admin_joysound_music_posts_path(filters: { delivery_deadline_on: 'active' }), headers: RESULTS_FRAME
      assert_equal %w[三十一から九十 九十日より先], row_titles.sort

      get admin_joysound_music_posts_path(filters: { joysound_url: 'blank' }), headers: RESULTS_FRAME
      assert_equal %w[期限切れ], row_titles
    end

    test 'a search matches the title and the artist' do
      create_music_post(title: '紅楼夢の曲', artist: 'ZUN')
      create_music_post(title: '別の曲', artist: '誰か')

      get admin_joysound_music_posts_path(q: '紅楼'), headers: RESULTS_FRAME
      assert_equal %w[紅楼夢の曲], row_titles

      get admin_joysound_music_posts_path(q: '誰か'), headers: RESULTS_FRAME
      assert_equal %w[別の曲], row_titles
    end

    test 'the monthly chart ignores the list conditions' do
      create_music_post(delivery_deadline_on: TODAY + 40)
      create_music_post(delivery_deadline_on: TODAY + 400)
      create_music_post(delivery_deadline_on: TODAY - 5)

      get admin_joysound_music_posts_path(q: '存在しない語')

      assert_select 'section[data-admin-deadline-months="2"]'
      assert_select '[data-admin-deadline-later="1"]'
      # 棒に入らない期限切れは、見出しの横にチップと同じ絞り込みへのリンクで出す。年の切れ目は 1 月の下に年を出す
      assert_select 'a[data-admin-deadline-expired="1"][href=?]', admin_joysound_music_posts_path(filters: { delivery_deadline_on: 'expired' }), text: /期限切れ 1件/
      assert_select '[data-admin-deadline-month="2027-01"]'
      assert_select '[data-admin-deadline-year]', text: '2027'
      assert_select '[data-admin-empty]'
    end

    # --- 詳細・編集 ---

    test 'the detail page shows the heading, the links, the registered song and the edit button' do
      post = create_music_post(title: '詳細のポスト', artist: '詳細アーティスト', producer: '詳細P', url: 'https://example.com/music-post/detail',
                               joysound_url: 'https://example.com/joysound/detail', delivery_deadline_on: TODAY + 10)
      song = create_song(display_artist: utasuki_artist, karaoke_type: 'JOYSOUND(うたスキ)', title: '配信曲の名前', url: post.joysound_url)

      get admin_joysound_music_post_path(post)

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'h1', text: '詳細のポスト'
      assert_select '[data-admin-detail-artist]', text: '詳細アーティスト'
      assert_select '[data-admin-remaining="soon"]', text: 'あと10日'
      assert_select '[data-admin-detail-info]', text: /詳細P/
      assert_select 'a[href=?][target="_blank"]', 'https://example.com/music-post/detail'
      assert_select '[data-admin-detail-joysound-url] a[href=?][target="_blank"]', 'https://example.com/joysound/detail'
      assert_select '[data-admin-detail-registration="registered"] a[href=?]', admin_song_path(song)
      assert_select '[data-admin-detail-registration="registered"]', text: /登録済み/
      assert_select 'a[href=?]', edit_admin_joysound_music_post_path(post)
    end

    test 'the detail page marks a post without a JOYSOUND URL' do
      get admin_joysound_music_post_path(create_music_post(joysound_url: ''))

      assert_select '[data-admin-detail-joysound-url]', text: '未設定'
      assert_select '[data-admin-detail-registration="missing_url"]', text: /URLなし/
    end

    test 'the detail page marks an unregistered post' do
      get admin_joysound_music_post_path(create_music_post(joysound_url: 'https://example.com/joysound/unregistered'))

      assert_select '[data-admin-detail-registration="unregistered"]', text: /未登録/
    end

    test 'the edit page changes only the JOYSOUND URL' do
      post = create_music_post(title: '編集前', joysound_url: '')

      get edit_admin_joysound_music_post_path(post)
      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'input[name="joysound_music_post[joysound_url]"]'
      assert_select 'input[name="joysound_music_post[title]"]', 0

      patch admin_joysound_music_post_path(post), params: { joysound_music_post: { joysound_url: 'https://example.com/joysound/after', title: '書き換え' } }

      assert_redirected_to admin_joysound_music_post_path(post)
      assert_equal 'https://example.com/joysound/after', post.reload.joysound_url
      assert_equal '編集前', post.title
    end

    # --- 操作（外部サイトと削除には触らない。実行はすべて差し替える） ---

    test 'the operations menu lists the four operations' do
      get admin_joysound_music_posts_path

      assert_select '[data-admin-operations-menu]' do
        %w[fetch_music_post fetch_music_post_song_joysound_url cleanup_expired_joysound_music_posts perform_full_joysound_music_post_maintenance].each do |key|
          assert_select "a[data-admin-operation-link='#{key}']"
        end
      end
    end

    test 'the expired cleanup page previews by default' do
      get operation_admin_joysound_music_posts_path(operation: 'cleanup_expired_joysound_music_posts')

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'h1', text: '期限切れを削除'
      assert_select 'input[type="checkbox"][name="operation_fields[dry_run]"][checked="checked"]'
      assert_select 'input[type="checkbox"][name="operation_fields[dry_run]"][required]', 0
    end

    test 'the full maintenance page lists its steps' do
      get operation_admin_joysound_music_posts_path(operation: 'perform_full_joysound_music_post_maintenance')

      assert_response :success
      assert_select 'h1', text: 'フルメンテナンス'
      assert_select '[data-admin-operation]', text: /期限切れクリーンアップ.*楽曲取得.*URL確認.*配信期限更新/m
    end

    test 'the fetch operation calls the scraper, reports progress and returns to its page' do
      progress_id = SecureRandom.uuid
      fetch = ->(progress: nil) { progress.call(percentage: 55, status: '外部サイト取得中', label: 'ミュージックポストを保存しています') }

      with_stubbed_class_method(JoysoundMusicPost, :fetch_music_post_entries, fetch) do
        perform_enqueued_jobs do
          post operation_admin_joysound_music_posts_path(operation: 'fetch_music_post'), params: { operation_progress_id: progress_id }
        end
      end

      assert_redirected_to operation_admin_joysound_music_posts_path(operation: 'fetch_music_post', operation_progress_id: progress_id)
      progress = OperationProgress.read(progress_id)
      assert_equal 'completed', progress[:state]
      assert_equal 100, progress[:percentage]
    end

    test 'the expired cleanup passes the preview option to the cleaner without deleting' do
      captured = nil
      cleaner = Struct.new(:result) do
        def cleanup_expired_records = result
      end.new({ checked: 1, deleted: 1, deleted_records: [], errors: [] })

      with_stubbed_class_method(JoysoundMusicPostCleaner, :new, lambda { |dry_run:, **|
        captured = dry_run
        cleaner
      }) do
        perform_enqueued_jobs do
          post operation_admin_joysound_music_posts_path(operation: 'cleanup_expired_joysound_music_posts'), params: { operation_fields: { dry_run: '1' } }
        end
      end

      assert captured
    end

    test 'the full maintenance runs the manager and returns to the operation page' do
      progress_id = SecureRandom.uuid
      maintenance_result = {
        cleanup: { deleted: 1, errors: [] }, fetch: { fetched: 2, errors: [] },
        refresh: { deleted: 3, errors: [] }, update_deadlines: { updated: 4, errors: [] }
      }
      manager = Struct.new(:result) do
        def perform_full_maintenance(progress: nil)
          progress&.call(percentage: 50, status: 'メンテナンス中', label: '実行中')
          result
        end
      end.new(maintenance_result)

      with_stubbed_class_method(JoysoundMusicPostManager, :new, -> { manager }) do
        perform_enqueued_jobs do
          post operation_admin_joysound_music_posts_path(operation: 'perform_full_joysound_music_post_maintenance'), params: { operation_progress_id: progress_id }
        end
      end

      assert_redirected_to operation_admin_joysound_music_posts_path(operation: 'perform_full_joysound_music_post_maintenance', operation_progress_id: progress_id)
      assert_equal 'completed', OperationProgress.read(progress_id)[:state]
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

    def utasuki_artist
      @utasuki_artist ||= create_display_artist(karaoke_type: 'JOYSOUND(うたスキ)')
    end

    def create_music_post(**attributes)
      JoysoundMusicPost.create!({
        title: "ポスト #{SecureRandom.hex(4)}", artist: 'テストアーティスト', producer: 'テストP', delivery_deadline_on: TODAY + 100,
        url: "https://example.com/music-post/#{SecureRandom.hex(8)}", joysound_url: "https://example.com/joysound/#{SecureRandom.hex(8)}"
      }.merge(attributes))
    end
  end
end
