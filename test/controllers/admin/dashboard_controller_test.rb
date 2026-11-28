require 'test_helper'

module Admin
  class DashboardControllerTest < ActionDispatch::IntegrationTest
    # ホームに出す件数（配信期限は更新画面に出す）
    HOME_METRICS = %i[original_missing circle_missing orphan_artists empty_circles unregistered_music_posts unregistered_dam_songs].freeze

    # 件数ごとに「絞り込みで外れるもの」と「残るもの」の両方を用意し、フィルターが効いていないと件数がずれるようにする
    setup do
      dam_artist = create_display_artist(karaoke_type: 'DAM')
      music_post_artist = create_display_artist(karaoke_type: 'JOYSOUND(うたスキ)')
      circled_artist = create_display_artist(karaoke_type: 'DAM')
      create_display_artist(name: '曲のないテストアーティスト')

      create_song(display_artist: dam_artist)
      create_song(display_artist: music_post_artist)
      create_song(display_artist: dam_artist).original_songs << create_original_song
      create_song(display_artist: circled_artist)
      DisplayArtistsCircle.create!(display_artist: circled_artist, circle: Circle.create!(name: '曲のあるテストサークル'))
      Circle.create!(name: '空のテストサークル')

      registered_dam = DamSong.create!(title: '登録済み候補', url: 'https://example.com/dam/registered', display_artist: dam_artist)
      DamSong.create!(title: '未登録候補', url: 'https://example.com/dam/unregistered', display_artist: dam_artist)
      create_song(display_artist: dam_artist, url: registered_dam.url)

      post_attributes = { artist: 'テストアーティスト', producer: 'テスト', delivery_deadline_on: 30.days.from_now.to_date }
      registered_post = JoysoundMusicPost.create!(title: '登録済み', url: 'https://example.com/mp/1', joysound_url: 'https://example.com/joy/mp1', **post_attributes)
      JoysoundMusicPost.create!(title: '未登録', url: 'https://example.com/mp/2', joysound_url: 'https://example.com/joy/mp2', **post_attributes)
      create_song(display_artist: music_post_artist, url: registered_post.joysound_url)
    end

    test 'home uses the new layout and marks itself current in the menu' do
      get admin_root_path

      assert_response :success
      assert_select 'title', 'ホーム | 東方カラオケ管理'
      assert_select 'body[data-admin-layout="next"]'
      assert_select 'script[src*="/admin_next"]'
      assert_select 'script[src*="/application"]', count: 0
      assert_select 'h1', 'ホーム'
      assert_select '[data-admin-nav] [aria-current="page"]', count: 1
      assert_select '[data-admin-nav-item="home"][aria-current="page"]'
      # 切り替え前の旧画面へは Turbo を使わずに移る
      assert_select "[data-admin-nav-item='#{old_screen_nav_item.key}'][data-turbo='false']"
      assert_select '[data-admin-nav-item="songs"][data-turbo]', count: 0
      assert_select '[data-admin-nav-item="home"][data-turbo]', count: 0
    end

    test 'collapsed menu groups are closed by the server and keep their links' do
      get admin_root_path

      assert_select '[data-controller="disclosure"]' do
        assert_select 'button[aria-expanded="false"][aria-controls=?]', 'admin-nav-group-3'
        assert_select '#admin-nav-group-3[hidden] [data-admin-nav-item="dam_songs"]'
      end
    end

    test 'header search sends the query to the songs list' do
      get admin_root_path

      assert_select '[data-controller="global-search"] form[role="search"][action=?][method="get"]', admin_songs_path do
        assert_select 'input[type="search"][name="q"][aria-keyshortcuts="/"]'
        assert_select 'button[aria-label="検索を閉じる"]'
      end
    end

    test 'without any update record the next action asks to run the full update' do
      get admin_root_path

      assert_select '[data-admin-next-action="stale"]' do
        assert_select '[data-admin-next-action-message]', text: /全体更新を実行しましょう（まだ記録がありません）/
        assert_select 'a[data-admin-next-action-link][href=?]', admin_workflow_path, text: /更新画面へ/
      end
      assert_select '[data-admin-nav-item="workflow"][aria-label="更新、更新が必要"]'
      assert_select '[data-admin-home-no-record]'
      assert_select '[data-admin-lane]', count: 0
    end

    test 'after a recent full update the next action points to manual work' do
      record_full_update

      get admin_root_path

      assert_select '[data-admin-next-action="original_missing"]' do
        # 原曲紐付けは PC 専用なので、スマホではボタンを出さずに案内だけを出す
        assert_select 'a[data-admin-pc-only][href=?][data-turbo="false"]', admin_karaoke_song_bulk_edit_path
        assert_select 'p', text: 'この作業は PC で開いてください。'
      end
      assert_select '[data-admin-home-full-update] [data-admin-status="completed"]'
      assert_select '[data-admin-home-full-update] time[datetime]'
      assert_select '[data-admin-lane="dam"] [data-admin-status="completed"]'
      assert_select '[data-admin-nav-item="workflow"] [data-admin-nav-mark]', count: 0
      # 原曲紐付けの行も、スマホでは押せない行にする
      assert_select '[data-admin-task="original_missing"] a[data-admin-pc-only]', 1
      assert_select '[data-admin-task="original_missing"] [data-admin-pc-only-row]', text: /PC で作業/
    end

    test 'a failed lane shows in the menu and in the next action' do
      record_full_update(state: 'partial', lane_states: { 'dam' => 'failed' })

      get admin_root_path

      assert_select '[data-admin-next-action="failed"] [data-admin-next-action-message]', text: /DAMの前回の更新が失敗しました/
      assert_select '[data-admin-nav-item="workflow"][aria-label="更新、前回失敗"]'
      assert_select '[data-admin-lane="dam"] [data-admin-status="failed"]'
      assert_select '[data-admin-lane="joysound"] [data-admin-status="completed"]'
    end

    test 'a running update comes first and links to its progress' do
      record_full_update
      OperationProgress::Record.create!(
        operation_key: 'workflow:full', state: 'running', status: 'running', label: '全体更新', percentage: 45, result: {}
      )

      get admin_root_path

      assert_select '[data-admin-next-action="running"]' do
        assert_select '[data-admin-next-action-message]', text: /45%/
        assert_select 'a[href=?]', admin_workflow_path
      end
      assert_select '[data-admin-nav-item="workflow"][aria-label="更新、実行中 45%"]'
      assert_select '[data-admin-home-full-update] [data-admin-status="running"]'
    end

    test 'a full update left running after its worker died shows as stopped' do
      record_full_update(finished_at: 3.days.ago)
      stale_time = OperationProgress::CACHE_TTL.ago - 1.minute
      OperationProgress::Record.create!(
        operation_key: 'workflow:full', state: 'running', status: 'running', label: '全体更新', percentage: 30, result: {},
        created_at: stale_time, updated_at: stale_time
      )

      get admin_root_path

      assert_select '[data-admin-home-full-update] [data-admin-status="failed"]', text: /中断/
      assert_select '[data-admin-next-action="running"]', count: 0
    end

    test 'every home count links to its list' do
      get admin_root_path

      assert_equal HOME_METRICS.map(&:to_s).sort, css_select('[data-admin-metric]').pluck('data-admin-metric').sort
    end

    # 1 テストで複数の一覧を開くと、別々のリクエストの同じ問い合わせが N+1 と判定されるので、件数ごとに分ける
    HOME_METRICS.map { |key| Metrics.fetch(key) }.each do |metric|
      test "home #{metric.key} count matches the list it links to" do
        get admin_root_path
        link = css_select("[data-admin-metric=\"#{metric.key}\"]").first
        count = link['data-admin-count']

        assert_operator count.to_i, :<, metric.resource.model.count, 'データが絞り込みで減らないと、一致を確かめたことにならない'

        get link['href']

        assert_response :success
        # 原曲未紐付けは原曲紐付けの画面へ、ほかは一覧へ移る。一覧は新しい画面（list: あり）か旧画面かで件数の出し方が違う
        if metric.key == :original_missing
          assert_select '.admin-page-count strong', count
        elsif metric.resource.list.present?
          assert_select '[data-admin-list-count=?]', count
        else
          assert_select '[data-admin-result-summary][data-total-count=?]', count
        end
      end
    end

    test 'song totals and link rate match the songs table' do
      get admin_root_path

      total = Song.count
      linked = Song.with_original_songs.count
      assert_select '[data-admin-home-songs-total]', total.to_fs(:delimited)
      assert_select '[data-admin-home-songs] [role="img"][aria-label^="配信曲の種別内訳: "]'
      assert_select '[data-admin-home-link-rate=?]', (linked * 100.0 / total).floor(1).to_s
    end

    test 'home stays within its query budget' do
      record_full_update

      statements = capture_sql_statements { get admin_root_path }

      assert_response :success
      assert_operator statements.size, :<=, 25, statements.join("\n")
    end

    private

    def record_full_update(state: 'completed', lane_states: {}, finished_at: 1.day.ago)
      lanes = OperationHistory::LANE_KEYS.index_with do |lane_key|
        lane_state = lane_states.fetch(lane_key, 'completed')
        { 'state' => lane_state, 'finished_at' => finished_at.iso8601, 'created_count' => 0, 'failed_count' => lane_state == 'completed' ? 0 : 1 }
      end
      OperationProgress::Record.create!(
        operation_key: 'workflow:full', state:, status: state, label: '全体更新', percentage: 100,
        result: { 'lanes' => lanes }, created_at: finished_at, updated_at: finished_at, finished_at:
      )
    end
  end
end
