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
      assert_select 'script[src*="/admin_next"]'
      assert_select 'script[src*="/application"]', count: 0
      assert_select 'h1', 'ホーム'
      assert_select '[data-admin-nav] [aria-current="page"]', count: 1
      assert_select '[data-admin-nav-item="home"][aria-current="page"]'
      # どの項目も Turbo で移る（data-turbo で切らない）
      assert_select '[data-admin-nav-item]', Admin::Navigation.items.size
      assert_select '[data-admin-nav-item][data-turbo]', count: 0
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
        # 原曲紐付けは PC 専用なので、スマホでは原曲未紐付けの配信曲一覧へ案内する（詳細で 1 曲ずつ紐付けられる）
        assert_select 'a.hidden.md\:inline-flex[data-admin-pc-only][href=?]:not([data-turbo])', admin_karaoke_song_bulk_edit_path
        assert_select 'p.md\:hidden', text: /スマホでは配信曲の詳細の「原曲」で、候補から選んで紐付けられます/
        assert_select 'a.md\:hidden[data-admin-next-action-mobile-link][href=?]', admin_songs_path(filters: { original_link: 'missing' })
      end
      assert_select '[data-admin-home-full-update] [data-admin-status="completed"]'
      assert_select '[data-admin-home-full-update] time[datetime]'
      assert_select '[data-admin-lane="dam"] [data-admin-status="completed"]'
      assert_select '[data-admin-nav-item="workflow"] [data-admin-nav-mark]', count: 0
      # 原曲紐付けの行も、スマホでは同じ件数の配信曲一覧へ移る
      assert_select '[data-admin-task="original_missing"] a.hidden.md\:grid[data-admin-pc-only][href=?]', admin_karaoke_song_bulk_edit_path
      assert_select '[data-admin-task="original_missing"] a.md\:hidden[data-admin-mobile-row][href=?]', admin_songs_path(filters: { original_link: 'missing' })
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
      # アーティストの件数も、押した先の一覧と同じ「件」で数える（「人」と混ぜない）
      assert_select '[data-admin-metric="orphan_artists"] .row-value', text: /\A[\d,]+件\z/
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
        # 原曲未紐付けは原曲紐付けの画面へ、ほかは一覧へ移る。どちらも件数を data-admin-list-count に出す
        assert_select '[data-admin-list-count=?]', count
      end
    end

    test 'song totals and link rate match the songs table' do
      get admin_root_path

      total = Song.count
      linked = Song.with_original_songs.count
      assert_select '[data-admin-home-songs-total]', total.to_fs(:delimited)
      assert_select '[data-admin-home-link-rate=?]', (linked * 100.0 / total).floor(1).to_s
    end

    # JOYSOUND とうたスキは同じ赤の系統で色では分けないので、種別ごとの行に名前と曲数を文字で出す（色だけに頼らない）
    test 'song counts by kind show one bar for all songs and a row per kind with its name and count' do
      get admin_root_path

      counts = Song.group(:karaoke_type).count.slice(*Admin::HomeSummary::KIND_ORDER).select { |_, count| count.positive? }
      assert_operator counts.size, :>=, 2, 'fixtures should have songs of at least two kinds'

      # 棒は 1 本で、区切りは曲数の比で伸びる（棒は飾りなので読み上げない。曲数と割合は行の文字で出している）
      assert_select '[data-admin-home-songs] [data-admin-home-kind-bar][aria-hidden="true"] > span', counts.size
      assert_select '[data-admin-home-songs] [data-admin-home-kind]', counts.size
      counts.each do |type, count|
        kind = Admin::Badges.kind(type)
        assert_select "[data-admin-home-kind-bar] > .tone-#{kind.tone}[style=?]", "flex: #{count} 1 0"
        assert_select "[data-admin-home-songs] [data-admin-home-kind=#{kind.tone}]" do
          assert_select "[data-admin-kind=#{kind.tone}]", text: kind.label
          assert_select '[data-admin-home-kind-count]', text: "#{count.to_fs(:delimited)}曲"
        end
      end
      percents = css_select('[data-admin-home-kind-percent]').map { |node| node.text.delete('%').to_f }
      assert_in_delta 100.0, percents.sum, 0.0001
    end

    # 1 テストで複数の一覧を開くと N+1 と判定されるので、種別ごとに分ける
    Admin::HomeSummary::KIND_ORDER.each do |type|
      tone = Admin::Badges.kind(type).tone
      test "home #{tone} song row links to the songs list with the same count" do
        create_song(display_artist: create_display_artist(karaoke_type: type))

        get admin_root_path
        link = css_select("[data-admin-home-kind-link=\"#{tone}\"]").first
        count = link['data-admin-count']

        assert_operator count.to_i, :<, Song.count, 'データが絞り込みで減らないと、一致を確かめたことにならない'

        get link['href']

        assert_response :success
        assert_select '[data-admin-list-count=?]', count
      end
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
