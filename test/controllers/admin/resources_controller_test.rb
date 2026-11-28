require 'test_helper'
require 'securerandom'

module Admin
  class ResourcesControllerTest < ActionDispatch::IntegrationTest
    include ResourcePathHelper

    setup do
      @original = Original.create!(code: '0001', title: '東方紅魔郷', short_title: '紅', original_type: 'windows', series_order: 6.0)
      @original_song = OriginalSong.create!(code: '000101', original: @original, title: '赤より紅い夢', composer: 'ZUN', track_number: 1)
      @circle = Circle.create!(name: '上海アリス幻樂団')
      @display_artist = DisplayArtist.create!(karaoke_type: 'DAM', name: 'ZUN', name_reading: 'ずん', url: 'https://example.com/artists/zun')
      @circle.display_artists << @display_artist
      @dam_song = DamSong.create!(display_artist: @display_artist, title: 'DAM Song', url: 'https://example.com/dam/song')
      @song = Song.create!(display_artist: @display_artist, karaoke_type: 'DAM', title: 'Karaoke Song', url: 'https://example.com/song')
      @song.original_songs << @original_song
      @delivery_model = KaraokeDeliveryModel.create!(name: 'LIVE DAM AiR', karaoke_type: 'DAM', order: 100)
      @song.karaoke_delivery_models << @delivery_model
      @joysound_song = JoysoundSong.create!(display_title: 'JOYSOUND Song', url: 'https://example.com/joysound/song')
      @joysound_music_post = JoysoundMusicPost.create!(
        title: 'Music Post Song',
        artist: 'ZUN',
        producer: 'producer',
        delivery_deadline_on: Admin::DeliveryDeadlineWindows.current_date,
        url: 'https://example.com/music-post/song'
      )
      @dam_artist_url = DamArtistUrl.create!(url: 'https://example.com/dam/artist')
      @dam_ouchikaraoke = SongWithDamOuchikaraoke.create!(song: @song, url: 'https://example.com/ouchikaraoke')
      @joysound_utasuki = SongWithJoysoundUtasuki.create!(song: @song, delivery_deadline_date: Admin::DeliveryDeadlineWindows.current_date, url: 'https://example.com/utasuki')
    end

    test 'dashboard renders navigation to admin resources' do
      get admin_root_path

      assert_response :success
      assert_select '.admin-dashboard-hero h1', text: '管理画面'
      assert_select '.admin-dashboard-feature-card', text: /配信曲/
      assert_select '.admin-dashboard-status-list', text: /原曲紐付け済み/
      assert_select '.admin-dashboard-status-card[aria-label="原曲紐付け状況"]'
      assert_select '.admin-dashboard-type-card[aria-labelledby="admin-dashboard-type-heading"] h2#admin-dashboard-type-heading', text: '配信種別'
      assert_select '.admin-dashboard-type-ring', text: /配信/
      assert_select '.admin-dashboard-type-legend dt', text: 'DAM'
      assert_select '.admin-dashboard-type-legend dt', text: 'JOYSOUND'
      assert_select '.admin-dashboard-type-legend dt', text: 'ミュージックポスト'
      assert_select '.admin-dashboard-section-heading h2', text: '優先確認'
      assert_select '.admin-dashboard-priority-card', text: /原曲未紐付け/
      assert_select '.admin-dashboard-priority-card', text: /期限切れ/
      assert_select '.admin-dashboard-delivery-summary h3', text: '配信種別の内訳'
      assert_select '.admin-dashboard-delivery-summary', text: /DAM/
      assert_select '.admin-dashboard-bar-group', false
      assert_select '.admin-dashboard-workflow', false
      assert_select 'a.admin-nav-link', text: /更新/
      assert_select 'aside.admin-sidebar[aria-label="管理サイドバー"]'
      assert_select 'nav#admin-navigation.admin-nav[aria-label="管理メニュー"]'
      assert_select '.admin-nav-group-primary[aria-label="メイン"] a.admin-nav-link-primary', text: /配信曲/
      assert_operator response.body.index('aria-label="メイン"'), :<, response.body.index('aria-label="運用"')
      assert_select '.admin-dashboard-action-link', text: 'DAM候補を配信曲へ登録'
      css_select('.admin-dashboard-action-group, .admin-dashboard-management-panel').each do |section|
        heading_id = section['aria-labelledby']
        assert heading_id.present?
        assert_select "##{heading_id}", text: section.at_css('h3').text
      end
      assert_select 'a.admin-skip-link[href="#admin-main-content"]', text: '本文へスキップ'
      assert_select 'main#admin-main-content.admin-main[aria-busy="false"][tabindex="-1"][data-admin-page-content]'
      assert_select '.admin-dashboard-insight-group h3', text: 'データ状態'
      assert_select '.admin-dashboard-insight-group h3', text: 'マスタデータ'
      assert_select '.admin-dashboard-insight-group h3', text: 'ミュージックポスト'
      assert_select '.admin-insight-card span', text: '原曲未紐付け'
      assert_select '.admin-insight-card span', text: '期限切れ'
      assert_select '.admin-dashboard-management-panel h3', text: 'メイン'
      assert_select '.admin-dashboard-management-panel h3', text: '配信管理'
      assert_select '.admin-dashboard-management-primary', text: /まず見る/
      assert_select '.admin-dashboard-management-primary', text: /配信曲/
      assert_select 'a.admin-dashboard-management-link', text: /原曲/
    end

    test 'admin basic auth is optional by default' do
      get admin_root_path

      assert_response :success
    end

    test 'admin basic auth challenges when configured without credentials' do
      with_admin_basic_auth(username: 'admin', password: 'secret') do
        get admin_root_path

        assert_response :unauthorized
        assert_match(/Basic realm="Touhou Karaoke Admin"/, response.headers['WWW-Authenticate'])
      end
    end

    test 'admin basic auth accepts matching credentials' do
      with_admin_basic_auth(username: 'admin', password: 'secret') do
        get admin_root_path, headers: basic_auth_headers('admin', 'secret')

        assert_response :success
        assert_select '.admin-dashboard-hero h1', text: '管理画面'
      end
    end

    test 'admin basic auth rejects mismatched credentials' do
      with_admin_basic_auth(username: 'admin', password: 'secret') do
        get admin_root_path, headers: basic_auth_headers('admin', 'wrong')

        assert_response :unauthorized
      end
    end

    test 'workflow page groups actions by delivery type' do
      get admin_workflow_path

      assert_response :success
      assert_select 'h1', text: '更新'
      assert_select '.admin-nav-link-active', text: /更新/
      assert_select 'a[aria-label="全体更新のステップ実行を開く"][href=?]', admin_workflow_steps_path('full')
      assert_select '.admin-workflow-group h2', text: 'DAM'
      assert_select '.admin-workflow-group h2', text: 'JOYSOUND'
      assert_select '.admin-workflow-group h2', text: 'うたスキ'
      assert_select '.admin-workflow-group h2', text: '共通作業'
      workflow_group_heading_ids = css_select('.admin-workflow-group[aria-labelledby]').pluck('aria-labelledby')
      assert_equal workflow_group_heading_ids.length, workflow_group_heading_ids.uniq.length
      workflow_group_heading_ids.each { |heading_id| assert_select "##{heading_id}", 1 }
      assert_select '.admin-workflow-action', text: /DAM候補一覧を取得/
      assert_select '.admin-workflow-action', text: /DAM候補一覧とDAMアーティストURLを作る/
      assert_select '.admin-workflow-action', text: /DAM楽曲URLから候補を追加/
      assert_select '.admin-workflow-action', text: /JOYSOUND楽曲URLから候補を追加/
      assert_select '.admin-workflow-action', text: /JOYSOUND候補を配信曲へ登録/
      assert_select '.admin-workflow-action', text: /ミュージックポスト一覧を取得/
      assert_select '.admin-workflow-action', text: /原曲未設定TSVをエクスポート/
      assert_select '.admin-workflow-action', { text: /楽曲TSVをエクスポート/, count: 0 }
      assert_select 'a.admin-workflow-run-link', text: /ステップ実行/
      assert_select 'a.admin-workflow-run-link[aria-label="DAMのステップ実行を開く"][href=?]', admin_workflow_steps_path('dam')
      assert_select 'a.admin-workflow-action', false
      assert_select 'button.admin-workflow-action[aria-label="DAM候補一覧を取得を個別実行"][data-admin-operation-trigger][data-admin-operation-resource="dam_song"][data-admin-operation-key="fetch_dam_touhou_songs"]'
      assert_select '.admin-workflow-action-number', text: '1'
      assert_select '.admin-workflow-metric', { text: /期限切れ/, count: 0 }
      assert_select '.admin-workflow-deadline-window-expired', text: /期限切れ/
      assert_select '.admin-workflow-question-list li', text: /うたスキ → JOYSOUND → DAM/
    end

    test 'workflow step page renders auto run and individual actions' do
      get admin_workflow_steps_path('full')

      assert_response :success
      assert_select 'h1', text: '全体更新'
      assert_select 'a[aria-label="運用ワークフローへ戻る"][href=?]', admin_workflow_path
      assert_select 'form[action=?]', admin_run_workflow_path('full')
      assert_confirmation_prompt 'button.btn-warning', '全体更新の自動実行を開始します。外部取得とDB更新を実行してよろしいですか？'
      assert_select 'button[aria-label="全体更新の自動実行を開始"]'
      assert_select '.admin-workflow-run-warning.alert.alert-warning', text: '自動実行は外部取得とDB更新を順番に開始するため、対象フローを確認してから開始してください。'
      assert_select '.admin-workflow-parallel-note', text: /JOYSOUNDとDAMを並列実行/
      assert_select 'ol[data-admin-workflow-step-list][aria-label="全体更新の実行ステップ"]'
      assert_select '[data-admin-workflow-runner][aria-labelledby="admin-workflow-runner-heading"] h2#admin-workflow-runner-heading', text: 'ステップ実行'
      detail_group_heading_ids = css_select('.admin-workflow-detail-group[aria-labelledby]').pluck('aria-labelledby')
      assert_equal detail_group_heading_ids.length, detail_group_heading_ids.uniq.length
      detail_group_heading_ids.each { |heading_id| assert_select "##{heading_id}", 1 }
      assert_select '.admin-workflow-step', text: /ミュージックポスト一覧を取得/
      assert_select '.admin-workflow-step', text: /JOYSOUND候補一覧を取得/
      assert_select '.admin-workflow-step', text: /JOYSOUND楽曲URLから候補を追加/
      assert_select '.admin-workflow-step', text: /DAM候補一覧を取得/
      assert_select '.admin-workflow-step', text: /DAM楽曲URLから候補を追加/
      assert_select '.admin-workflow-step-progress', text: '未実行'
      assert_select 'button[data-admin-operation-trigger][data-admin-operation-key="fetch_dam_touhou_songs"]', text: /個別実行/
      assert_select 'button[aria-label="DAM候補一覧を取得を個別実行"][data-admin-operation-trigger]'
    end

    test 'workflow common page excludes selection required actions' do
      get admin_workflow_steps_path('common')

      assert_response :success
      assert_select '.admin-workflow-step', text: /原曲未設定TSVをエクスポート/
      assert_select '.admin-workflow-action-number', { text: '任意', minimum: 1 }
      assert_select '.admin-workflow-action-number', { text: /\A\d+\z/, count: 0 }
      assert_select '.admin-workflow-step', { text: /楽曲TSVをエクスポート/, count: 0 }
      assert_select 'button[data-admin-operation-key="export_songs"]', 0
    end

    test 'resource action guide hides actions that are available in workflow' do
      get admin_dam_songs_path

      assert_response :success
      assert_select '.admin-operation-guide', 0

      get admin_songs_path

      assert_response :success
      assert_select 'a[href=?]', admin_karaoke_song_bulk_edit_path, text: /原曲紐付け/
      assert_select '.admin-operation-guide-item', text: /楽曲TSVをエクスポート/
      assert_select '.admin-operation-guide-item', { text: /原曲未設定TSVをエクスポート/, count: 0 }
      assert_select '.admin-operation-guide-item', { text: /DAM候補を配信曲へ登録/, count: 0 }
    end

    test 'collection operation and selection controls use unique DOM ids' do
      get admin_songs_path, params: {
        q: 'テスト',
        sort: 'title',
        direction: 'asc',
        filters: { karaoke_type: 'dam' }
      }

      assert_response :success

      progress_ids = css_select('input[name="operation_progress_id"]').filter_map { |node| node['id'] }
      assert_equal progress_ids.length, progress_ids.uniq.length

      operation_input_ids = css_select('input[id^="admin-operation-input-"]').pluck('id')
      assert_equal operation_input_ids.length, operation_input_ids.uniq.length

      operation_label_ids = css_select('label[for^="admin-operation-input-"]').pluck('for')
      assert_equal operation_input_ids.sort, operation_label_ids.sort

      selected_ids = css_select('input[data-admin-resource-select]').pluck('id')
      assert_equal selected_ids.length, selected_ids.uniq.length
      assert(selected_ids.all? { |id| id.start_with?('admin-selected-id-') })

      view_mode_ids = css_select('input[name="view_mode"]').filter_map { |node| node['id'] }
      assert_equal view_mode_ids.length, view_mode_ids.uniq.length
      assert_select '[data-admin-infinite-scroll-retry][hidden]', 1
      assert_select '[data-admin-resource-content][aria-busy="false"][tabindex="-1"]'
      assert_select '.admin-result-summary[role="status"][aria-live="polite"][aria-atomic="true"]'
      assert_select 'th.admin-table-field-karaoke-type[aria-label="カラオケ種別"][aria-sort="none"]'
      assert_select 'th.admin-table-field-title[aria-label="タイトル"][aria-sort="ascending"]'
      assert_select 'th.admin-table-field-updated-at[aria-label="更新日時"][aria-sort="none"]'
    end

    test 'workflow dry run controls are individually associated with their labels' do
      get admin_workflow_steps_path('dam')

      assert_response :success

      dry_run_ids = css_select('input[type="checkbox"][name="operation_fields[dry_run]"]').pluck('id')
      label_ids = css_select('label[for^="admin-operation-input-"]').filter_map do |node|
        node['for'] if node['for'].include?('-dry_run')
      end

      assert_operator dry_run_ids.length, :>, 1
      assert_equal dry_run_ids.length, dry_run_ids.uniq.length
      assert_equal dry_run_ids.sort, label_ids.sort
    end

    test 'cleanup orphan display artists operation renders tsv output checkbox' do
      get operation_admin_display_artists_path(operation: 'cleanup_orphan_display_artists')

      assert_response :success
      assert_select 'h1', text: '孤立アーティストを削除'
      assert_select 'input[type="checkbox"][name="operation_fields[dry_run]"][checked="checked"]'
      assert_select '.admin-checkbox-field', text: /削除せず対象を確認する/
      assert_select 'input[type="checkbox"][name="operation_fields[export_tsv]"][checked="checked"]'
      assert_select '.admin-checkbox-field', text: /削除したアーティストをTSVで出力する/
      assert_select '[data-admin-operation-confirm]', text: '実行する'
    end

    test 'workflow step page shows active run status' do
      run_id = SecureRandom.uuid
      WorkflowRunProgress.create!(run_id, workflow: WorkflowDefinition.fetch('dam'))

      get admin_workflow_steps_path('dam')

      assert_response :success
      assert_select '.admin-workflow-status[role="status"][aria-live="polite"][aria-atomic="false"]', text: /実行状況/
      assert_select '.admin-workflow-status[aria-labelledby="admin-workflow-status-heading"] h2#admin-workflow-status-heading', text: '実行状況'
      assert_select '[data-admin-workflow-status-label]', text: 'DAMを開始待ちです'
      assert_select '[data-admin-workflow-status-state]', text: 'ジョブ待機中'
      assert_select '[data-admin-workflow-status-current]', text: 'DAM候補一覧を取得'
      assert_select '[data-admin-workflow-status-count]', text: '0 / 3'
      assert_select '[data-admin-workflow-current-step]', text: '現在: DAM候補一覧を取得'
      assert_select '.admin-workflow-step-progress', text: '順番待ち'
      assert_select '[data-admin-workflow-results][hidden]'
      assert_select 'button[disabled]', text: /自動実行中/
      assert_select '[data-admin-workflow-runner][data-admin-workflow-run-id=?]', run_id
    end

    test 'workflow run enqueues background job' do
      assert_enqueued_with(job: WorkflowRunJob, queue: 'admin_operations') do
        post admin_run_workflow_path('dam')
      end

      assert_redirected_to %r{/admin/workflow/dam\?run_id=}
      run_id = response.redirect_url[/run_id=([0-9a-f-]{36})/, 1]
      payload = WorkflowRunProgress.read(run_id)
      assert_equal 'queued', payload[:state]
      assert_equal 'DAM', payload.dig(:workflow, :workflow_label)
      assert_equal 3, payload.dig(:workflow, :total_steps)
    end

    test 'workflow progress endpoint returns not found for an unknown run id' do
      run_id = SecureRandom.uuid

      get admin_workflow_progress_path('dam', run_id:)

      assert_response :not_found
      assert_equal 'unknown', response.parsed_body['state']
      assert_equal '状態不明', response.parsed_body['status']
    end

    test 'workflow progress endpoint returns the current run payload' do
      run_id = SecureRandom.uuid
      WorkflowRunProgress.create!(run_id, workflow: WorkflowDefinition.fetch('dam'))

      get admin_workflow_progress_path('dam', run_id:)

      assert_response :success
      assert_equal 'queued', response.parsed_body['state']
      assert_equal 'DAM', response.parsed_body.dig('workflow', 'workflow_label')
    end

    test 'workflow progress polling does not count workflow metrics' do
      run_id = SecureRandom.uuid
      WorkflowRunProgress.create!(run_id, workflow: WorkflowDefinition.fetch('full'))

      statements = capture_sql_statements { get admin_workflow_progress_path('full', run_id:) }

      assert_response :success
      assert_empty statements.grep(/COUNT\(/i), '進捗のポーリングでフローの指標を数えてはいけない'
      assert_operator statements.size, :<=, 3
    end

    test 'workflow run redirects to active overlapping run instead of starting duplicate' do
      run_id = SecureRandom.uuid
      WorkflowRunProgress.create!(run_id, workflow: WorkflowDefinition.fetch('full'))
      job_count = enqueued_jobs.size

      post admin_run_workflow_path('dam')

      assert_equal job_count, enqueued_jobs.size
      assert_redirected_to admin_workflow_steps_path('full', run_id:)
      assert_equal '全体更新を実行中のため、新しい自動実行は開始しませんでした。', flash[:alert]
    end

    test 'workflow page explains blocked auto run as warning' do
      run_id = SecureRandom.uuid
      WorkflowRunProgress.create!(run_id, workflow: WorkflowDefinition.fetch('full'))

      get admin_workflow_steps_path('dam')

      assert_response :success
      assert_select '.admin-workflow-status.alert.alert-warning', text: /重複実行を避けるため/
      assert_select '.admin-workflow-status[aria-labelledby="admin-workflow-status-heading"] h2#admin-workflow-status-heading', text: '実行状況'
      assert_select 'a[href=?]', admin_workflow_steps_path('full', run_id:), text: /実行中の状況を見る/
    end

    test 'workflow progress keeps step detail after lifecycle updates' do
      run_id = SecureRandom.uuid
      workflow = WorkflowDefinition.fetch('music_post')
      WorkflowRunProgress.create!(run_id, workflow:)
      WorkflowRunProgress.start!(run_id, workflow:)
      child_progress_id = SecureRandom.uuid
      WorkflowRunProgress.mark_step!(
        run_id,
        'music_post:music_post:joysound_music_post:fetch_music_post',
        status: 'running',
        progress_id: child_progress_id
      )
      OperationProgress.update!(
        child_progress_id,
        state: 'running',
        percentage: 42,
        status: '取得中',
        label: 'ミュージックポスト一覧を取得しています'
      )

      payload = WorkflowRunProgress.read(run_id)

      assert_equal 'running', payload[:state]
      assert_equal 7, payload.dig(:workflow, :steps).size
      assert_equal 'ミュージックポスト一覧を取得', payload.dig(:workflow, :current_step, :label)
      assert_equal 6, payload[:percentage]
    end

    test 'workflow step page shows completed result details' do
      run_id = SecureRandom.uuid
      workflow = WorkflowDefinition.fetch('dam')
      WorkflowRunProgress.create!(run_id, workflow:)
      WorkflowRunProgress.start!(run_id, workflow:)
      child_progress_id = SecureRandom.uuid
      OperationProgress.complete!(child_progress_id, label: 'DAM候補一覧を取得しました', detail: 'DB変更: DAM候補一覧 追加2件')
      WorkflowRunProgress.mark_step!(
        run_id,
        'dam:dam:dam_song:fetch_dam_touhou_songs',
        status: 'completed',
        progress_id: child_progress_id,
        attempt: 1,
        detail: 'DB変更: DAM候補一覧 追加2件'
      )

      get admin_workflow_steps_path('dam', run_id:)

      assert_response :success
      assert_select '[data-admin-workflow-results][role="status"][aria-live="polite"][aria-atomic="true"]:not([hidden])'
      assert_select '[data-admin-workflow-results][aria-labelledby="admin-workflow-results-heading"] h2#admin-workflow-results-heading', text: '実行結果'
      assert_select '.admin-workflow-result-item', text: /DAM候補一覧を取得/
      assert_select '.admin-workflow-result-item', text: /DAM候補一覧 追加2件/
    end

    test 'all resources render index and show pages' do
      resource_records.each do |resource, record|
        with_request_scoped_prosopite_scan { get admin_resources_path(resource) }

        assert_response :success, "#{resource.key} index should render"
        assert_select 'tbody tr td:not(.admin-actions-column)', { minimum: 1 }, "#{resource.key} index should render data cells"
        assert_select 'tbody tr[data-admin-row-href]', { minimum: 1 }, "#{resource.key} index rows should link to show pages"

        with_request_scoped_prosopite_scan { get admin_resource_path(resource, record) }

        assert_response :success, "#{resource.key} show should render"
      end
    end

    test 'all resource indexes stay within bounded query counts' do
      resource_records.each_key do |resource|
        sql = with_request_scoped_prosopite_scan do
          capture_sql { get admin_resources_path(resource), params: { per_page: 24 } }
        end

        assert_response :success, "#{resource.key} index should render"
        assert_operator sql.size, :<=, 30, "#{resource.key} index issued too many SQL queries: #{sql.size}"
      end
    end

    test 'display artist index rows link to show page' do
      get admin_display_artists_path

      assert_response :success
      assert_select '.admin-table-scroll-hint[role="note"]', text: /横にスクロールすると全項目を確認できます。操作列は右端に固定表示されます。/
      assert_select '.admin-table-wrap[aria-describedby="admin-table-scroll-hint-display_artist"]'
      assert_select %(tbody tr[data-admin-row-href="#{admin_display_artist_path(@display_artist)}"]), { minimum: 1 }
    end

    test 'resource index does not nest links in linked field values' do
      get admin_songs_path, params: { q: @song.title }

      assert_response :success
      assert_select 'td.admin-table-field-display-artist > a[href=?]', admin_display_artist_path(@display_artist), text: /ZUN/
      assert_select 'td.admin-table-field-display-artist a a', 0

      get admin_dam_songs_path, params: { q: @dam_song.title }

      assert_response :success
      assert_select 'td.admin-table-field-display-artist a a', 0
      assert_select 'td.admin-table-field-url a a', 0
    end

    test 'display artist index shows linked circles in first column' do
      later_circle = Circle.create!(name: '後から表示')
      DisplayArtistsCircle.find_by!(display_artist: @display_artist, circle: @circle).update!(created_at: 2.days.ago)
      DisplayArtistsCircle.create!(display_artist: @display_artist, circle: later_circle, created_at: 1.day.ago)

      get admin_display_artists_path, params: { q: @display_artist.name }

      assert_response :success
      assert_select 'thead th:first-child.admin-table-field-circles', text: 'サークル'
      assert_select %(tbody tr[data-admin-row-href="#{admin_display_artist_path(@display_artist)}"] td:first-child.admin-table-field-circles), text: "#{@circle.name}、#{later_circle.name}"
    end

    test 'show page renders title labels identifiers and badge fields' do
      get admin_song_path(@song)

      assert_response :success
      assert_select 'h1', text: '[DAM] Karaoke Song'
      assert_select '.admin-detail-identity code', text: @song.id.to_s

      get admin_original_path(@original)

      assert_response :success
      assert_select '.admin-detail-identity code', text: @original.code
      assert_select '.admin-badge', text: 'windows'

      get admin_original_song_path(@original_song)

      assert_response :success
      assert_select 'h1', text: '[紅] 赤より紅い夢'
      assert_select '.admin-detail-identity code', text: @original_song.code
    end

    test 'member operation panel is labelled by its heading' do
      get admin_karaoke_delivery_model_path(@delivery_model)

      assert_response :success
      assert_select '.admin-operations[aria-labelledby="admin-operations-heading-karaoke_delivery_model"] h2#admin-operations-heading-karaoke_delivery_model', text: '操作'
    end

    test 'search filters index by allowed columns' do
      Circle.create!(name: '検索対象外')

      get admin_circles_path, params: { q: '上海' }

      assert_response :success
      assert_select 'td', text: '上海アリス幻樂団'
      assert_select 'td', { text: '検索対象外', count: 0 }
    end

    test 'filters DAM candidates by song registration' do
      artist = create_display_artist(karaoke_type: 'DAM')
      registered = DamSong.create!(title: '登録済みのDAM候補', url: 'https://example.com/dam/registered', display_artist: artist)
      unregistered = DamSong.create!(title: '未登録のDAM候補', url: 'https://example.com/dam/unregistered', display_artist: artist)
      create_song(display_artist: artist, url: registered.url)

      get admin_dam_songs_path, params: { filters: { song_registration: 'unregistered' } }

      assert_response :success
      assert_select 'td', text: unregistered.title
      assert_select 'td', { text: registered.title, count: 0 }
    end

    test 'filters music posts by song registration' do
      attributes = { artist: 'テストアーティスト', producer: 'テスト', delivery_deadline_on: 30.days.from_now.to_date }
      registered = JoysoundMusicPost.create!(title: '登録済みのポスト', url: 'https://example.com/mp/r', joysound_url: 'https://example.com/joy/r', **attributes)
      unregistered = JoysoundMusicPost.create!(title: '未登録のポスト', url: 'https://example.com/mp/u', joysound_url: 'https://example.com/joy/u', **attributes)
      JoysoundMusicPost.create!(title: 'URLなしのポスト', url: 'https://example.com/mp/n', **attributes)
      create_song(display_artist: create_display_artist(karaoke_type: 'JOYSOUND(うたスキ)'), url: registered.joysound_url)

      get admin_joysound_music_posts_path, params: { filters: { song_registration: 'unregistered' } }

      assert_response :success
      assert_select 'tbody tr', 1
      assert_select 'td', text: unregistered.title
    end

    test 'filters songs added in the last 7 days' do
      recent = create_song(title: '最近追加した配信曲')
      old = create_song(title: '前に追加した配信曲')
      old.update_columns(created_at: 8.days.ago) # rubocop:disable Rails/SkipsModelValidations

      get admin_songs_path, params: { filters: { created_since: 'last_7_days' } }

      assert_response :success
      assert_select 'td', text: recent.title
      assert_select 'td', { text: old.title, count: 0 }
    end

    test 'filters artists that have songs but no circle' do
      waiting = create_display_artist(name: 'サークル待ちのアーティスト')
      create_song(display_artist: waiting)
      create_display_artist(name: '曲のないアーティスト')

      get admin_display_artists_path, params: { filters: { circle_setup: 'missing' } }

      assert_response :success
      assert_select 'tbody tr', 1
      assert_select 'td', text: waiting.name
    end

    test 'filters circles by deletion candidates' do
      candidate = Circle.create!(name: '削除候補サークル')
      linked_circle = Circle.create!(name: '削除対象外サークル')
      linked_circle.display_artists << create_display_artist

      get admin_circles_path, params: { filters: { deletion_candidate: 'only' } }

      assert_response :success
      assert_select 'tbody tr', 1
      assert_select 'td', text: candidate.name
      assert_select 'td', { text: linked_circle.name, count: 0 }
      assert_select 'input[type="radio"][name="filters[deletion_candidate]"][value="only"][checked="checked"]'
    end

    test 'shows delete confirmation for empty circles in the index' do
      circle = Circle.create!(name: '一覧削除確認サークル')

      get admin_circles_path, params: { q: circle.name }

      assert_response :success
      assert_select 'form[data-admin-delete-confirmation=?]', 'サークル「一覧削除確認サークル」を削除します。この操作は取り消せません。削除してよろしいですか？'
      assert_select 'dialog.modal[data-admin-delete-confirmation-dialog][aria-describedby="admin-delete-confirmation-message"]'
      assert_select 'p#admin-delete-confirmation-message[data-admin-delete-confirmation-message][aria-live="polite"]'
    end

    test 'filters index independently from keyword search' do
      DisplayArtist.create!(karaoke_type: 'JOYSOUND', name: 'JOYSOUND Artist', url: 'https://example.com/joysound-artist')

      get admin_display_artists_path, params: { filters: { karaoke_type: 'dam' } }

      assert_response :success
      assert_select 'td', text: 'ZUN'
      assert_select 'td', { text: 'JOYSOUND Artist', count: 0 }
      assert_select 'input[name="filters[karaoke_type]"][value="dam"][checked="checked"]'
    end

    test 'ignores undefined filter values safely' do
      DisplayArtist.create!(karaoke_type: 'JOYSOUND', name: 'JOYSOUND Artist', url: 'https://example.com/joysound-artist')

      get admin_display_artists_path, params: { filters: { karaoke_type: 'invalid' } }

      assert_response :success
      assert_select 'td', text: 'ZUN'
      assert_select 'td', text: 'JOYSOUND Artist'
    end

    test 'searches songs by display artist name' do
      other_artist = DisplayArtist.create!(
        karaoke_type: 'DAM',
        name: 'Search Target Artist',
        url: 'https://example.com/search-target-artist'
      )
      target_song = Song.create!(
        display_artist: other_artist,
        karaoke_type: 'DAM',
        title: 'Artist Search Song',
        url: 'https://example.com/artist-search-song'
      )

      get admin_songs_path, params: { q: other_artist.name }

      assert_response :success
      assert_select 'td', text: target_song.title
      assert_select 'td', { text: @song.title, count: 0 }
    end

    test 'filters songs by original link status' do
      missing_song = Song.create!(display_artist: @display_artist, karaoke_type: 'DAM', title: 'Missing Original Song', url: 'https://example.com/missing')

      get admin_songs_path, params: { filters: { original_link: 'missing' } }

      assert_response :success
      assert_select 'td', text: missing_song.title
      assert_select 'td', { text: @song.title, count: 0 }

      get admin_songs_path, params: { filters: { original_link: 'linked' } }

      assert_response :success
      assert_select 'td', text: @song.title
      assert_select 'td', { text: missing_song.title, count: 0 }
    end

    test 'filters songs by original song category' do
      original_song = OriginalSong.create!(code: '000198', original: @original, title: 'オリジナル', composer: 'ZUN', track_number: 98)
      original_category_song = Song.create!(
        display_artist: @display_artist,
        karaoke_type: 'DAM',
        title: 'Original Filter Song',
        url: 'https://example.com/original-filter'
      )
      original_category_song.original_songs << original_song
      missing_song = Song.create!(
        display_artist: @display_artist,
        karaoke_type: 'DAM',
        title: 'Missing Filter Song',
        url: 'https://example.com/missing-filter'
      )

      get admin_songs_path, params: { filters: { original_category: 'touhou_arrange' } }

      assert_response :success
      assert_select 'td', text: @song.title
      assert_select 'td', { text: original_category_song.title, count: 0 }
      assert_select 'td', { text: missing_song.title, count: 0 }

      get admin_songs_path, params: { filters: { original_category: 'original_or_other' } }

      assert_response :success
      assert_select 'td', text: original_category_song.title
      assert_select 'td', { text: @song.title, count: 0 }
      assert_select 'td', { text: missing_song.title, count: 0 }

      get admin_songs_path, params: { filters: { original_category: 'missing' } }

      assert_response :success
      assert_select 'td', text: missing_song.title
      assert_select 'td', { text: @song.title, count: 0 }
      assert_select 'td', { text: original_category_song.title, count: 0 }
    end

    test 'filters songs by original category without duplicate rows for multiple originals' do
      extra_original_song = OriginalSong.create!(code: '000197', original: @original, title: 'ほおずきみたいに紅い魂', composer: 'ZUN', track_number: 2)
      multi_original_song = Song.create!(
        display_artist: @display_artist,
        karaoke_type: 'DAM',
        title: 'Multiple Original Filter Song',
        url: 'https://example.com/multiple-original-filter'
      )
      multi_original_song.original_songs << [@original_song, extra_original_song]

      get admin_songs_path, params: { q: multi_original_song.title, filters: { original_category: 'touhou_arrange' } }

      assert_response :success
      assert_select %(tbody tr[data-admin-row-href="#{admin_song_path(multi_original_song)}"]), 1
      assert_select 'td', text: multi_original_song.title
    end

    test 'song index shows service status columns in information order' do
      @song.update!(
        youtube_url: 'https://youtube.example/watch',
        apple_music_url: 'https://music.apple.example/song',
        spotify_url: 'https://spotify.example/track'
      )

      get admin_songs_path, params: { q: @song.title }

      assert_response :success
      assert_select 'table.admin-table-resource-song'
      assert_select 'table.admin-table-resource-song caption.admin-sr-only', text: '配信曲一覧'
      assert_select 'table.admin-table-resource-song thead th[scope="col"]', minimum: 1
      assert_select 'thead th:nth-child(2)', text: 'カラオケ種別'
      assert_select 'thead th.admin-table-field-karaoke-type'
      assert_select 'thead th:nth-child(3)', text: 'タイトル'
      assert_select 'thead th.admin-table-field-title'
      assert_select 'thead th:nth-child(4)', text: 'アーティスト'
      assert_select 'thead th.admin-table-field-display-artist'
      assert_select 'thead th:nth-child(5)', text: '原曲紐付け'
      assert_select 'thead th.admin-table-field-original-songs-link-status'
      assert_select 'thead th:nth-child(6)', text: '原曲数'
      assert_select 'thead th.admin-table-field-original-songs-count-label'
      assert_select 'thead th:nth-child(7)', text: '分類'
      assert_select 'thead th.admin-table-field-original-song-category-label'
      assert_select 'thead th:nth-child(8)', text: '動画'
      assert_select 'thead th:nth-child(9)', text: '音楽配信'
      assert_select 'thead th', text: '更新日時'
      formatted_updated_at = @song.updated_at.in_time_zone('Asia/Tokyo').strftime('%Y/%m/%d %H:%M')
      assert_select 'td', text: /#{Regexp.escape(formatted_updated_at)}/
      assert_select '.admin-badge', text: 'あり'
      assert_select 'td', text: '1曲'
      assert_select '.admin-badge', text: '東方アレンジ'
      assert_select '.admin-service-badge-active', text: 'YouTube'
      assert_select '.admin-service-badge-active', text: 'Apple'
      assert_select '.admin-service-badge-active', text: 'Spotify'
      assert_select 'th', { text: 'touhou', count: 0 }
    end

    test 'song index shows original song status for missing and original other songs' do
      original_song = OriginalSong.create!(code: '000199', original: @original, title: 'オリジナル', composer: 'ZUN', track_number: 99)
      original_category_song = Song.create!(display_artist: @display_artist, karaoke_type: 'DAM', title: 'Original Category Song', url: 'https://example.com/original-category')
      original_category_song.original_songs << original_song
      missing_song = Song.create!(display_artist: @display_artist, karaoke_type: 'DAM', title: 'Missing Category Song', url: 'https://example.com/missing-category')

      get admin_songs_path, params: { q: 'Category Song' }

      assert_response :success
      assert_select 'td', text: original_category_song.title
      assert_select 'td', text: missing_song.title
      assert_select '.admin-badge', text: 'オリジナル・その他'
      assert_select '.admin-badge', text: '未紐付け'
      assert_select '.admin-badge', text: 'なし'
      assert_select 'td', text: '0曲'
    end

    test 'sorts index by updated at column' do
      older_circle = Circle.create!(name: 'Updated Sort Old')
      newer_circle = Circle.create!(name: 'Updated Sort New')
      older_circle.update!(updated_at: 2.days.ago)
      newer_circle.update!(updated_at: 1.hour.ago)

      get admin_circles_path, params: { q: 'Updated Sort', sort: 'updated_at', direction: 'desc' }

      assert_response :success
      assert_select 'thead th', text: '更新日時'
      assert_select 'tbody tr:first-child td', text: newer_circle.name
      assert_select 'tbody tr:first-child.admin-row-updated'
      assert_select 'tbody tr:first-child .admin-update-badge-update', text: '更新'
      assert_select 'a.admin-sort-link-active .admin-sort-label', text: '更新日時'
      assert_select 'th.admin-table-field-updated-at[aria-sort="descending"] a[aria-label="更新日時（降順）。クリックで既定の並び順に戻す"]'
    end

    test 'marks recently created resources in index' do
      Circle.create!(name: 'Recently Created Marker')

      get admin_circles_path, params: { q: 'Recently Created Marker' }

      assert_response :success
      assert_select 'tbody tr.admin-row-created'
      assert_select '.admin-update-badge-create', text: '追加'
    end

    test 'filters songs by video and music service presence' do
      service_song = Song.create!(
        display_artist: @display_artist,
        karaoke_type: 'DAM',
        title: 'Service Linked Song',
        url: 'https://example.com/service-linked',
        nicovideo_url: 'https://nicovideo.example/watch',
        spotify_url: 'https://spotify.example/track'
      )

      get admin_songs_path, params: { filters: { video_service: { nicovideo: 'present' }, music_service: { spotify: 'present' } } }

      assert_response :success
      assert_select 'td', text: service_song.title
      assert_select 'td', { text: @song.title, count: 0 }
      assert_select 'input[name="filters[video_service][nicovideo]"][value="present"][checked="checked"]'
      assert_select 'input[name="filters[music_service][spotify]"][value="present"][checked="checked"]'

      get admin_songs_path, params: { filters: { video_service: { youtube: 'missing' }, music_service: { spotify: 'missing' } } }

      assert_response :success
      assert_select 'td', text: @song.title
      assert_select 'td', { text: service_song.title, count: 0 }
    end

    test 'chooses filter controls by option count and combinability' do
      get admin_songs_path

      assert_response :success
      assert_select 'input[type="radio"][name="filters[karaoke_type]"]'
      assert_select 'fieldset.admin-filter-choice-group[aria-label="カラオケ種別"]'
      assert_select 'input[type="radio"][name="filters[original_link]"][value="linked"]'
      assert_select 'input[type="radio"][name="filters[original_link]"][value="missing"]'
      assert_select 'fieldset.admin-filter-choice-group[aria-label="原曲紐付け"]'
      assert_select 'input[type="radio"][name="filters[original_category]"][value="touhou_arrange"]'
      assert_select 'input[type="radio"][name="filters[original_category]"][value="original_or_other"]'
      assert_select 'input[type="radio"][name="filters[original_category]"][value="missing"]'
      assert_select 'input[type="radio"][name="filters[video_service][youtube]"][value="present"]'
      assert_select 'input[type="radio"][name="filters[video_service][youtube]"][value="missing"]'
      assert_select 'input[type="radio"][name="filters[music_service][spotify]"][value="present"]'
      assert_select 'input[type="radio"][name="filters[music_service][spotify]"][value="missing"]'

      get admin_original_songs_path

      assert_response :success
      assert_select 'select[name="filters[original_type]"][aria-label="原作種別"]'
    end

    test 'filters original resources by enum values' do
      Original.create!(code: '0002', title: '旧作', short_title: '旧', original_type: 'pc98', series_order: 1.0)

      get admin_originals_path, params: { filters: { original_type: 'windows' } }

      assert_response :success
      assert_select 'td', text: '東方紅魔郷'
      assert_select 'td', { text: '旧作', count: 0 }
    end

    test 'sorts index by sortable columns and cycles back to default' do
      Circle.create!(name: 'Sort Circle B')
      Circle.create!(name: 'Sort Circle A')

      get admin_circles_path, params: { q: 'Sort Circle', sort: 'name', direction: 'asc' }

      assert_response :success
      assert_select 'tbody tr:first-child td', text: 'Sort Circle A'
      assert_select 'a.admin-sort-link-active .admin-sort-label', text: 'サークル名'
      assert_select 'th.admin-table-field-name[aria-sort="ascending"] a[aria-label="サークル名（昇順）。クリックで降順に変更"]'

      get admin_circles_path, params: { q: 'Sort Circle', sort: 'name', direction: 'desc' }

      assert_response :success
      assert_select 'tbody tr:first-child td', text: 'Sort Circle B'
      assert_select 'th.admin-table-field-name[aria-sort="descending"]'
      assert_select 'a.admin-sort-link-active' do |links|
        href = links.first['href']
        assert_includes href, 'q=Sort+Circle'
        assert_not_includes href, 'sort='
        assert_not_includes href, 'direction='
      end
    end

    test 'sorts index by displayed count columns' do
      empty_circle = Circle.create!(name: 'Count Sort Empty')
      many_circle = Circle.create!(name: 'Count Sort Many')
      artist_one = DisplayArtist.create!(karaoke_type: 'DAM', name: 'Count Sort Artist 1', url: 'https://example.com/count-sort-1')
      artist_two = DisplayArtist.create!(karaoke_type: 'DAM', name: 'Count Sort Artist 2', url: 'https://example.com/count-sort-2')
      many_circle.display_artists << [artist_one, artist_two]
      Song.create!(display_artist: artist_one, karaoke_type: 'DAM', title: 'Count Sort Song', url: 'https://example.com/count-sort-song')

      get admin_circles_path, params: { q: 'Count Sort', sort: 'display_artists_count', direction: 'desc' }

      assert_response :success
      assert_select 'tbody tr:first-child td', text: many_circle.name
      assert_select 'tbody tr:last-child td', text: empty_circle.name
      assert_select 'a.admin-sort-link-active .admin-sort-label', text: 'アーティスト数'

      get admin_circles_path, params: { q: 'Count Sort', sort: 'songs_count', direction: 'desc' }

      assert_response :success
      assert_select 'tbody tr:first-child td', text: many_circle.name
      assert_select 'tbody tr:last-child td', text: empty_circle.name
      assert_select 'a.admin-sort-link-active .admin-sort-label', text: '曲数'
    end

    test 'sorts index by belongs to association display column' do
      artist_a = DisplayArtist.create!(karaoke_type: 'DAM', name: 'Association Sort Artist A', url: 'https://example.com/association-sort-a')
      artist_b = DisplayArtist.create!(karaoke_type: 'DAM', name: 'Association Sort Artist B', url: 'https://example.com/association-sort-b')
      song_b = Song.create!(display_artist: artist_b, karaoke_type: 'DAM', title: 'Association Sort Song B', url: 'https://example.com/association-sort-song-b')
      song_a = Song.create!(display_artist: artist_a, karaoke_type: 'DAM', title: 'Association Sort Song A', url: 'https://example.com/association-sort-song-a')

      get admin_songs_path, params: { q: 'Association Sort Song', sort: 'display_artist', direction: 'asc' }

      assert_response :success
      assert_select 'tbody tr', 2
      assert_select 'tbody tr:first-child td', text: song_a.title
      assert_select 'tbody tr:last-child td', text: song_b.title
      assert_select 'a.admin-sort-link-active .admin-sort-label', text: 'アーティスト'
    end

    test 'circle index loads displayed association counts in batch' do
      Circle.create!(name: 'N+1 Count Circle Empty')

      3.times do |index|
        circle = Circle.create!(name: "N+1 Count Circle #{index}")
        artist = DisplayArtist.create!(karaoke_type: 'DAM', name: "N+1 Count Artist #{index}", url: "https://example.com/n-plus-one-count-#{index}")
        circle.display_artists << artist
        Song.create!(display_artist: artist, karaoke_type: 'DAM', title: "N+1 Count Song #{index}", url: "https://example.com/n-plus-one-count-song-#{index}")
      end

      sql = capture_sql do
        get admin_circles_path, params: { q: 'N+1 Count Circle' }
      end

      assert_response :success
      assert_select 'tbody tr', 4
      per_circle_count_queries = sql.count { |statement| statement.match?(/WHERE "display_artists_circles"."circle_id" = \$\d+/) }
      assert_equal 0, per_circle_count_queries
      assert(sql.any? { |statement| statement.include?('GROUP BY "display_artists_circles"."circle_id"') })
    end

    test 'song index uses eager loaded originals for displayed counts' do
      3.times do |index|
        song = Song.create!(
          display_artist: @display_artist,
          karaoke_type: 'DAM',
          title: "N+1 Original Count Song #{index}",
          url: "https://example.com/n-plus-one-original-count-song-#{index}"
        )
        song.original_songs << create_original_song(code: "n1-original-count-#{index}")
      end

      sql = capture_sql do
        get admin_songs_path, params: { q: 'N+1 Original Count Song' }
      end

      assert_response :success
      assert_select 'tbody tr', 3
      per_song_original_count_queries = sql.count do |statement|
        statement.include?('SELECT COUNT(*) FROM "original_songs"') && statement.include?('"songs_original_songs"."song_id" =')
      end
      assert_equal 0, per_song_original_count_queries
      assert(sql.any? { |statement| statement.include?('FROM "songs_original_songs"') && statement.include?('"songs_original_songs"."song_id" IN') })
    end

    test 'display artist index preloads songs used by destroy policy' do
      3.times do |index|
        artist = DisplayArtist.create!(karaoke_type: 'DAM', name: "N+1 Policy Artist #{index}", url: "https://example.com/n-plus-one-policy-#{index}")
        Song.create!(display_artist: artist, karaoke_type: 'DAM', title: "N+1 Policy Song #{index}", url: "https://example.com/n-plus-one-policy-song-#{index}")
      end

      sql = capture_sql do
        get admin_display_artists_path, params: { q: 'N+1 Policy Artist' }
      end

      assert_response :success
      assert_select 'tbody tr', 3
      per_artist_policy_queries = sql.count { |statement| statement.match?(/SELECT 1 AS one FROM "songs" WHERE "songs"."display_artist_id" = \$\d+ LIMIT \$\d+/) }
      assert_equal 0, per_artist_policy_queries
      assert(sql.any? { |statement| statement.include?('FROM "songs"') && statement.include?('"songs"."display_artist_id" IN') })
    end

    test 'filters delivery models by karaoke type' do
      joysound_model_name = "JOYSOUND MAX #{SecureRandom.hex(4)}"
      KaraokeDeliveryModel.create!(name: joysound_model_name, karaoke_type: 'JOYSOUND', order: 101)

      get admin_karaoke_delivery_models_path, params: { filters: { karaoke_type: 'DAM' } }

      assert_response :success
      assert_select 'td', text: 'LIVE DAM AiR'
      assert_select 'td', { text: joysound_model_name, count: 0 }
    end

    test 'filters joysound songs by service flags' do
      disabled_song = JoysoundSong.create!(display_title: 'Disabled JOYSOUND Song', url: 'https://example.com/joysound/disabled')
      enabled_song = JoysoundSong.create!(
        display_title: 'Smartphone JOYSOUND Song',
        url: 'https://example.com/joysound/smartphone',
        smartphone_service_enabled: true
      )

      get admin_joysound_songs_path, params: { filters: { service_enabled: 'smartphone' } }

      assert_response :success
      assert_select 'td', text: enabled_song.display_title
      assert_select 'td', { text: disabled_song.display_title, count: 0 }
    end

    test 'filters music posts by joysound url presence' do
      linked_post = JoysoundMusicPost.create!(
        title: 'Linked Music Post',
        artist: 'ZUN',
        producer: 'producer',
        delivery_deadline_on: Admin::DeliveryDeadlineWindows.current_date,
        url: 'https://example.com/music-post/linked',
        joysound_url: 'https://example.com/joysound/linked'
      )

      get admin_joysound_music_posts_path, params: { filters: { joysound_url: 'present' } }

      assert_response :success
      assert_select 'td', text: linked_post.title
      assert_select 'td', { text: @joysound_music_post.title, count: 0 }
    end

    test 'filters music posts by delivery deadline window and sorts by remaining days' do
      later_post = JoysoundMusicPost.create!(
        title: 'Later Music Post',
        artist: 'ZUN',
        producer: 'producer',
        delivery_deadline_on: Admin::DeliveryDeadlineWindows.current_date + 45,
        url: 'https://example.com/music-post/later'
      )
      soon_post = JoysoundMusicPost.create!(
        title: 'Soon Music Post',
        artist: 'ZUN',
        producer: 'producer',
        delivery_deadline_on: Admin::DeliveryDeadlineWindows.current_date + 10,
        url: 'https://example.com/music-post/soon'
      )

      get admin_joysound_music_posts_path, params: { filters: { delivery_deadline_on: 'days_31_to_90' } }

      assert_response :success
      assert_equal ['', 'expired', 'within_30_days', 'days_31_to_90', 'over_90_days', 'active'],
                   css_select('input[type="radio"][name="filters[delivery_deadline_on]"]').pluck('value')
      assert_select 'th', text: /残り日数/
      assert_select 'td', text: later_post.title
      assert_select 'td', text: 'あと45日'
      assert_select 'td', { text: @joysound_music_post.title, count: 0 }

      get admin_joysound_music_posts_path, params: { filters: { delivery_deadline_on: 'within_30_days' }, sort: 'remaining_days', direction: 'asc' }

      assert_response :success
      assert_select 'td', text: '今日まで'
      assert_select 'td', { text: later_post.title, count: 0 }
      assert_operator response.body.index(@joysound_music_post.title), :<, response.body.index(soon_post.title)

      get admin_joysound_music_posts_path, params: { filters: { delivery_deadline_on: 'within_30_days' }, sort: 'remaining_days', direction: 'desc' }

      assert_operator response.body.index(soon_post.title), :<, response.body.index(@joysound_music_post.title)
    end

    test 'music post workflow marks empty urgent windows as needing no action' do
      get admin_workflow_steps_path('music_post')

      assert_response :success
      assert_select '.admin-workflow-deadline-window-expired.admin-workflow-deadline-window-empty .admin-workflow-deadline-window-hint-none', text: '対応なし'
      assert_select '.admin-workflow-deadline-window-expired .admin-workflow-deadline-window-badge', false
      assert_select '.admin-workflow-deadline-window-within-30-days:not(.admin-workflow-deadline-window-empty) .admin-workflow-deadline-window-hint-auto', text: /自動\s*手順4で毎回取り直し/
    end

    test 'music post workflow shows the delivery deadline range, windows and months' do
      JoysoundMusicPost.create!(
        title: 'Later Music Post',
        artist: 'ZUN',
        producer: 'producer',
        delivery_deadline_on: Admin::DeliveryDeadlineWindows.current_date + 45,
        url: 'https://example.com/music-post/later'
      )
      JoysoundMusicPost.create!(
        title: 'Expired Music Post',
        artist: 'ZUN',
        producer: 'producer',
        delivery_deadline_on: Admin::DeliveryDeadlineWindows.current_date - 3,
        url: 'https://example.com/music-post/expired'
      )
      sorted_list_path = ->(value) { admin_joysound_music_posts_path(filters: { delivery_deadline_on: value }, sort: 'delivery_deadline_on', direction: 'asc') }

      [admin_workflow_path, admin_workflow_steps_path('music_post')].each do |path|
        get path

        assert_response :success
        assert_select '.admin-workflow-metric', { text: /期限切れ/, count: 0 }
        assert_select '.admin-workflow-deadlines', 1
        assert_select '.admin-workflow-deadlines h3', text: '配信期限'
        assert_select '.admin-workflow-deadlines-range', text: /最短\s*#{Admin::DeliveryDeadlineWindows.current_date.to_fs(:db)}\s*（今日まで）\s*〜\s*最長\s*#{(Admin::DeliveryDeadlineWindows.current_date + 45).to_fs(:db)}\s*（あと45日）/
        assert_select '.admin-workflow-deadlines-link[href=?]', sorted_list_path.call('active'), text: /期限内 2件を一覧で見る/
        assert_select '.admin-workflow-deadline-window', 4
        # 対応の目安はリンク名に含めない（押すと削除されると誤解させない）
        assert_select '.admin-workflow-deadline-window-expired .admin-workflow-deadline-window-link[href=?]', sorted_list_path.call('expired'), text: /\A\s*期限切れ\s*1\s*件\s*\z/
        assert_select '.admin-workflow-deadline-window-expired .admin-workflow-deadline-window-hint-action', text: /要対応\s*一覧から「期限切れを削除」/
        assert_select '.admin-workflow-deadline-window-within-30-days .admin-workflow-deadline-window-link[href=?]', sorted_list_path.call('within_30_days'), text: /\A\s*残り30日以内\s*1\s*件\s*\z/
        assert_select '.admin-workflow-deadline-window-days-31-to-90', text: /\A\s*残り31〜90日\s*1\s*件\s*\z/
        assert_select '.admin-workflow-deadline-window-over-90-days.admin-workflow-deadline-window-empty', text: /残り91日以上\s*0\s*件/
      end

      expected_months = Enumerator.produce(Admin::DeliveryDeadlineWindows.current_date.beginning_of_month, &:next_month).take_while { |month| month <= (Admin::DeliveryDeadlineWindows.current_date + 45).beginning_of_month }

      get admin_workflow_steps_path('music_post')

      assert_select '.admin-workflow-deadline-months h4', text: '月別の件数（期限内）'
      assert_select '.admin-workflow-deadline-month', expected_months.size
      assert_select '.admin-workflow-deadline-month:first-child .admin-workflow-deadline-month-label', text: /#{expected_months.first.year}年\s*#{expected_months.first.month}月/
      assert_select '#admin-workflow-detail-group-music_post', text: '現在の状況'
      assert_operator response.body.index('現在の状況'), :<, response.body.index('id="admin-workflow-runner-heading"')

      get admin_workflow_path

      assert_select '.admin-workflow-deadline-months', false

      get admin_workflow_steps_path('full')

      assert_select '#admin-workflow-detail-group-full', text: '現在の状況'
      assert_select '.admin-workflow-deadlines h3', text: 'うたスキの配信期限'
      assert_select '.admin-workflow-deadline-window', 4

      get admin_workflow_steps_path('dam')

      assert_select '.admin-workflow-deadlines', false
    end

    test 'pagination limits index records' do
      30.times { |index| Circle.create!(name: "Circle #{index}") }

      get admin_circles_path, params: { per_page: 24, view_mode: 'paginated' }

      assert_response :success
      assert_select 'tbody tr', 24
      assert_select '.admin-pagination[aria-label="サークルのページ移動"] span[aria-current="page"]', text: '1 / 2'
      assert_select 'a.admin-view-mode-button-active[aria-current="true"]', text: 'ページ送り'
    end

    test 'index links operations to dedicated action pages' do
      get admin_songs_path

      assert_response :success
      assert_select 'a.admin-nav-link-active[aria-current="page"]', text: /配信曲/
      assert_select 'form.admin-inline-operation', false
      assert_select '.admin-operation-guide'
      assert_select '.admin-operation-guide-kicker', text: '配信曲'
      assert_select '.admin-operation-guide h2', text: '運用アクション'
      assert_select '.admin-operation-guide-group h3', text: 'TSV入出力'
      assert_select '.admin-operation-guide-group h3', { text: '外部取得', count: 0 }
      operation_groups = css_select('.admin-operation-guide-group')
      operation_groups.each do |group|
        heading_id = group['aria-labelledby']
        assert heading_id.present?
        assert_select "##{heading_id}", text: group.at_css('h3').text
      end
      assert_select '.admin-operation-guide-item[data-admin-operation-trigger][data-admin-operation-resource="song"][data-admin-operation-key="export_songs"][data-admin-operation-label="楽曲TSVをエクスポート"] strong', text: '楽曲TSVをエクスポート'
      assert_select '.admin-operation-guide-cta', text: /対象を選択して実行/
      assert_select '.admin-operation-guide-meta small', text: '選択必須'
      assert_select '.admin-operation-guide-meta small', text: 'バックグラウンド'
      assert_select 'th.admin-select-column input[data-admin-resource-select-all][aria-checked="false"]'
      assert_select '.admin-selection-toolbar[role="status"][aria-live="polite"][aria-atomic="true"]'
      assert_select '.admin-selection-toolbar [data-admin-selection-count]', text: '0'
      assert_select '.admin-selection-toolbar [data-admin-selection-note]', text: '一括操作を実行するには、対象行を選択してください。'
      assert_select '.admin-selection-toolbar button[data-admin-resource-selection-clear][disabled]', text: /選択解除/
      assert_select 'input[data-admin-resource-select]', 1
      assert_select '.admin-table-scroll-hint[role="note"]', text: /横にスクロールすると全項目を確認できます。/
      assert_select '.admin-table-wrap[aria-describedby="admin-table-scroll-hint-song"]'
      assert_select 'dialog[data-admin-operation-modal][aria-labelledby="admin-operation-modal-title-song"]'
      assert_select '#admin-operation-modal-title-song[data-admin-operation-modal-title]'
      assert_select '[data-admin-operation-panel="export_songs"][aria-labelledby="admin-operation-modal-title-song"]'
      assert_select '[data-admin-operation-panel="export_songs"] form[data-admin-operation-form][data-admin-operation-inline-confirmation="true"][data-admin-operation-selection-required="true"]'
      assert_select '[data-admin-operation-panel="export_songs"] [data-admin-operation-selected-ids]'
      assert_select '[data-admin-operation-panel="export_songs"] .admin-operation-selection-summary.alert.alert-warning[role="status"][aria-live="polite"][aria-atomic="true"]'
      assert_select '[data-admin-operation-panel="export_songs"] [data-admin-operation-selection-note]', text: '対象を選択してください。'
      assert_select '[data-admin-operation-panel="export_songs"] button[aria-label="楽曲TSVをエクスポートをキャンセル"][data-admin-operation-modal-cancel]'
      assert_select '[data-admin-operation-panel="export_songs"] button[data-admin-operation-submit][disabled][aria-describedby]'
      assert_select '[data-admin-operation-panel="export_songs"] [data-admin-operation-submit-note][role="status"][aria-live="polite"][aria-atomic="true"]', text: '対象を選択すると実行できます。'
      assert_select '.admin-display-settings .admin-operation-dropdown-wrap', false
      assert_select '.admin-table-controls .admin-table-display-settings'
      assert_select '.admin-view-mode-group[role="group"][aria-label="表示方式"]'
      assert_select 'a.admin-operation-guide-item[href=?][data-admin-operation-trigger][data-admin-operation-resource="song"][data-admin-operation-key="export_songs"][data-admin-operation-label="楽曲TSVをエクスポート"] strong', operation_admin_songs_path(operation: 'export_songs'), text: '楽曲TSVをエクスポート'
    end

    test 'all operations have explicit descriptions' do
      ResourceRegistry.all.each_value do |resource|
        resource.operations.each do |operation|
          assert operation.description.present?, "#{resource.key} #{operation.key} should have a description"
          assert_not_equal operation.confirmation, operation.description, "#{resource.key} #{operation.key} should not reuse confirmation as description" if operation.confirmation.present?
        end
      end
    end

    test 'filters are collapsible and open when active' do
      get admin_songs_path

      assert_response :success
      assert_select 'details.admin-filter-disclosure'
      assert_select 'details.admin-filter-disclosure[open]', false
      assert_select 'input#admin-filter-panel-state[data-admin-filter-disclosure-state][value="closed"]'

      get admin_songs_path, params: { filters: { karaoke_type: 'dam' } }

      assert_response :success
      assert_select 'details.admin-filter-disclosure[open]'
      assert_select '.admin-filter-active-count', text: '1件指定中'
      assert_select 'input#admin-filter-panel-state[value="open"]'
    end

    test 'filter disclosure state overrides active filter default' do
      get admin_songs_path, params: { filters: { karaoke_type: 'dam' }, filter_panel: 'closed' }

      assert_response :success
      assert_select 'details.admin-filter-disclosure[open]', false
      assert_select 'input#admin-filter-panel-state[value="closed"]'

      get admin_songs_path, params: { filter_panel: 'open' }

      assert_response :success
      assert_select 'details.admin-filter-disclosure[open]'
      assert_select 'input#admin-filter-panel-state[value="open"]'
    end

    test 'presence filter choices identify their service group' do
      get admin_songs_path

      assert_response :success
      assert_select '.admin-presence-filter-row[role="group"][aria-label="YouTube"]'
      assert_select '.admin-presence-filter-row[role="group"][aria-label="ニコニコ"]'
      assert_select 'input#filters_video_service_youtube_present[aria-label="YouTube: あり"]'
      assert_select 'input#filters_video_service_nicovideo_missing[aria-label="ニコニコ: なし"]'
      assert_select 'input#filters_music_service_apple_music_present[aria-label="Apple: あり"]'
    end

    test 'index explains empty filtered results near the table' do
      get admin_songs_path, params: { q: '一致しない検索語' }

      assert_response :success
      assert_select 'input[type="search"][name="q"][aria-label="配信曲をキーワード検索"]'
      assert_select '.admin-table-wrap.admin-table-wrap-empty[tabindex="0"][role="region"][aria-label="配信曲一覧"]'
      assert_select 'tbody tr', 0
      assert_select '.admin-selection-toolbar', false
      assert_select '.admin-table-scroll-hint', false
      assert_select '.admin-empty-state.alert[role="status"]'
      assert_select '.admin-empty-state p', text: '条件に一致するデータがありません'
      assert_select '.admin-empty-state span', text: 'キーワードや絞り込み条件を見直すか、条件をクリアしてください。'
      assert_select '.admin-empty-state a[href=?]', admin_songs_path, text: /条件をクリア/
    end

    test 'row delete confirmation names the target record' do
      artist = DisplayArtist.create!(karaoke_type: 'DAM', name: '削除確認アーティスト', url: 'https://example.com/delete-confirmation')

      get admin_display_artists_path, params: { q: artist.name }

      assert_response :success
      assert_select 'form[data-admin-delete-confirmation=?]', 'アーティスト「[DAM] 削除確認アーティスト」を削除します。この操作は取り消せません。削除してよろしいですか？'
    end

    test 'show delete confirmation names the target record' do
      artist = DisplayArtist.create!(karaoke_type: 'DAM', name: '詳細削除確認アーティスト', url: 'https://example.com/show-delete-confirmation')

      get admin_display_artist_path(artist)

      assert_response :success
      assert_select 'form[data-admin-delete-confirmation=?]', 'アーティスト「[DAM] 詳細削除確認アーティスト」を削除します。この操作は取り消せません。削除してよろしいですか？'
    end

    test 'show uses inline empty states for missing related data' do
      artist = DisplayArtist.create!(karaoke_type: 'DAM', name: '関連なしアーティスト', url: 'https://example.com/no-related')

      get admin_display_artist_path(artist)

      assert_response :success
      assert_select '.admin-inline-empty-state.alert', text: '関連データはありません。'
    end

    test 'index uses infinite scroll by default' do
      30.times { |index| Circle.create!(name: "Infinite Circle #{index}") }

      get admin_circles_path, params: { per_page: 24 }

      assert_response :success
      assert_select 'tbody tr', 24
      assert_select '.admin-pagination', false
      assert_select '.admin-table-wrap .admin-infinite-scroll[role="status"][aria-live="polite"][aria-atomic="true"][aria-busy="false"][data-next-url]'
      assert_select 'a.admin-view-mode-button-active[aria-current="true"]', text: '無限スクロール'
    end

    test 'infinite scroll rows endpoint returns next page html and next url' do
      30.times { |index| Circle.create!(name: "Infinite Row #{index}") }

      get admin_circles_path, params: { per_page: 24, page: 2, view_mode: 'infinite', partial: 'rows' }

      assert_response :success
      assert_equal 'application/json', response.media_type
      payload = response.parsed_body
      assert_includes payload['html'], '<tr class='
      assert_nil payload['next_url']
    end

    test 'async index endpoint returns replaceable admin resource content' do
      get admin_circles_path, params: { partial: 'content', sort: 'display_artists_count', direction: 'asc' }

      assert_response :success
      assert_equal 'application/json', response.media_type
      payload = response.parsed_body
      assert_includes payload['html'], 'data-admin-resource-content'
      assert_includes payload['html'], 'アーティスト数'
      assert_not_includes payload['html'], '<aside class="admin-sidebar"'
    end

    test 'creates writable resource' do
      assert_difference -> { Circle.count }, 1 do
        post admin_circles_path, params: { circle: { name: '新規サークル' } }
      end

      assert_redirected_to admin_circle_path(Circle.order(:created_at).last)
      assert_equal 'create', Admin::ChangeLog.last.event
      assert_equal 'サークル', Admin::ChangeLog.last.resource_label
    end

    test 'resource writes invalidate dashboard counts' do
      with_cache_store(ActiveSupport::Cache::MemoryStore.new) do
        Rails.cache.write(DashboardCache::KEY, { total_songs: 1 })

        post admin_circles_path, params: { circle: { name: '集計無効化サークル' } }
        assert_redirected_to admin_circle_path(Circle.order(:created_at).last)
        assert_not Rails.cache.exist?(DashboardCache::KEY)

        Rails.cache.write(DashboardCache::KEY, { total_songs: 1 })
        patch admin_song_path(@song), params: { song: { youtube_url: 'https://youtube.example/cache-invalidation' } }
        assert_redirected_to admin_song_path(@song)
        assert_not Rails.cache.exist?(DashboardCache::KEY)

        artist = DisplayArtist.create!(karaoke_type: 'DAM', name: '集計無効化削除', url: 'https://example.com/cache-invalidation')
        Rails.cache.write(DashboardCache::KEY, { total_songs: 1 })
        delete admin_display_artist_path(artist)
        assert_redirected_to admin_display_artists_path
        assert_not Rails.cache.exist?(DashboardCache::KEY)
      end
    end

    test 'does not create a circle with a duplicate name' do
      assert_no_difference -> { Circle.count } do
        post admin_circles_path, params: { circle: { name: @circle.name } }
      end

      assert_response :unprocessable_content
      assert_select '.admin-errors', text: /すでに存在します|has already been taken/
    end

    test 'returns to form on validation error' do
      assert_no_difference -> { KaraokeDeliveryModel.count } do
        post admin_karaoke_delivery_models_path, params: { karaoke_delivery_model: { name: '', karaoke_type: 'DAM', order: 200 } }
      end

      assert_response :unprocessable_content
      assert_select '.admin-errors[role="alert"][aria-live="assertive"][data-admin-form-error-summary]'
      assert_select '.admin-errors a[href="#karaoke_delivery_model_name"]', text: /機種名/
      assert_select '.admin-form-row-invalid input[name="karaoke_delivery_model[name]"][aria-invalid="true"][aria-describedby="karaoke_delivery_model_name_error"]'
      assert_select '#karaoke_delivery_model_name_error.admin-field-errors', text: /機種名/
    end

    test 'renders edit form for writable resource' do
      get edit_admin_song_path(@song)

      assert_response :success
      assert_select 'section.admin-panel[aria-label="配信曲の編集フォーム"] form.admin-form'
      assert_select 'form'
      assert_select 'input[name="song[youtube_url]"]'
    end

    test 'does not render circle selector on display artist basic edit form' do
      get edit_admin_display_artist_path(@display_artist)

      assert_response :success
      assert_select '[data-admin-searchable-select]', 0
      assert_select 'input[name="display_artist[name_reading]"]'
      assert_select 'input[name="display_artist[url]"]'
    end

    test 'renders circle association dialog on display artist show page' do
      other_circle = Circle.create!(name: '追加サークル')

      get admin_display_artist_path(@display_artist)

      assert_response :success
      assert_select '.admin-related-section[aria-labelledby="admin-detail-association-circles"] h3#admin-detail-association-circles', text: 'サークル'
      assert_select '.admin-related-section header button[aria-label="[DAM] ZUNのサークルを紐付け"][data-admin-association-dialog-trigger="display-artist-circles"]', text: /紐付け/
      assert_select 'dialog[aria-labelledby="admin-association-dialog-title-display-artist-circles"][data-admin-association-dialog="display-artist-circles"]'
      assert_select '#admin-association-dialog-title-display-artist-circles', text: 'サークルを紐付け'
      assert_select '[data-admin-searchable-select]'
      assert_select 'label[for="admin_searchable_select_display_artist_circle_ids-search"]', text: 'サークル'
      assert_select 'input[type="search"][data-admin-searchable-select-search][id="admin_searchable_select_display_artist_circle_ids-search"][placeholder="サークルを検索"][aria-controls="admin_searchable_select_display_artist_circle_ids-options"][aria-expanded="false"][aria-haspopup="listbox"][aria-describedby="admin_searchable_select_display_artist_circle_ids-status"]'
      assert_select '[data-admin-original-song-search][id]', count: 0
      assert_select '[data-admin-searchable-select-chips]'
      assert_select '[data-admin-searchable-select-options][id="admin_searchable_select_display_artist_circle_ids-options"][role="listbox"][aria-label="サークルの候補"][aria-multiselectable="true"][hidden="hidden"]'
      assert_select 'p#admin_searchable_select_display_artist_circle_ids-status[data-admin-searchable-select-status][role="status"][aria-live="polite"][aria-atomic="true"]'
      assert_select 'input[type="hidden"][name="display_artist[circle_ids][]"][value=""]'
      assert_select '[data-admin-searchable-select-values][data-input-name="display_artist[circle_ids][]"]'
      assert_select '[data-admin-searchable-select-values] input[type="hidden"][name="display_artist[circle_ids][]"][value=?]', @circle.id.to_s
      ids = css_select('[id]').filter_map { |element| element['id'] }
      assert_equal ids.uniq, ids
      assert_select 'button[aria-label="サークル紐付けを更新"]', text: /更新/
      assert_select 'button[aria-label="サークル紐付けをキャンセル"][data-admin-association-dialog-close]', text: /キャンセル/
      assert_select '[data-admin-searchable-select-option]', text: @circle.name do
        assert_select '[aria-selected="true"]'
        assert_select 'input[type="checkbox"][name]', 0
        assert_select 'input[type="checkbox"][value=?][checked="checked"]', @circle.id.to_s
      end
      assert_select '[data-admin-searchable-select-option]', text: other_circle.name do
        assert_select '[aria-selected="false"]'
        assert_select 'input[type="checkbox"][name]', 0
        assert_select 'input[type="checkbox"][value=?]', other_circle.id.to_s
      end
    end

    test 'renders display artist circles by first linked time' do
      later_circle = Circle.create!(name: '後から紐付け')
      unselected_circle = Circle.create!(name: 'AAA未選択')
      DisplayArtistsCircle.find_by!(display_artist: @display_artist, circle: @circle).update!(created_at: 2.days.ago)
      DisplayArtistsCircle.create!(display_artist: @display_artist, circle: later_circle, created_at: 1.day.ago)

      get admin_display_artist_path(@display_artist)

      assert_response :success
      circle_section = css_select('.admin-related-section').find { |section| section.at_css('h3')&.text == 'サークル' }
      assert_equal [@circle.name, later_circle.name], circle_section.css('.admin-related-list a').map(&:text)

      option_labels = css_select('[data-admin-searchable-select-option] span').map(&:text)
      assert_equal [@circle.name, later_circle.name], option_labels.first(2)
      assert_includes option_labels, unselected_circle.name

      hidden_values = css_select('[data-admin-searchable-select-values] input[name="display_artist[circle_ids][]"]').pluck('value')
      assert_equal [@circle.id, later_circle.id], hidden_values
    end

    test 'updates resource through strong parameters' do
      patch admin_song_path(@song), params: {
        song: {
          title: 'Ignored Title',
          youtube_url: 'https://youtube.com/watch?v=example'
        }
      }

      assert_redirected_to admin_song_path(@song)
      @song.reload
      assert_equal 'Karaoke Song', @song.title
      assert_equal 'https://youtube.com/watch?v=example', @song.youtube_url
      assert_equal 'update', Admin::ChangeLog.last.event
      assert_equal 'YouTube URL', Admin::ChangeLog.last.changed_fields.fetch('youtube_url').fetch('label')

      follow_redirect!
      assert_select '.admin-change-event-update', text: '更新'
      assert_select '.admin-change-field dt', text: 'YouTube URL'
    end

    test 'updates display artist circle links through edit form' do
      other_circle = Circle.create!(name: '差し替えサークル')

      patch admin_display_artist_path(@display_artist), params: {
        display_artist: {
          name_reading: @display_artist.name_reading,
          url: @display_artist.url,
          circle_ids: [other_circle.id]
        }
      }

      assert_redirected_to admin_display_artist_path(@display_artist)
      assert_equal [other_circle.id], @display_artist.reload.circle_ids
    end

    test 'clears display artist circle links through edit form' do
      patch admin_display_artist_path(@display_artist), params: {
        display_artist: {
          name_reading: @display_artist.name_reading,
          url: @display_artist.url,
          circle_ids: ['']
        }
      }

      assert_redirected_to admin_display_artist_path(@display_artist)
      assert_empty @display_artist.reload.circle_ids
    end

    test 'destroys resource when policy allows it' do
      artist = DisplayArtist.create!(karaoke_type: 'DAM', name: 'No Songs', url: 'https://example.com/no-songs')

      assert_difference -> { DisplayArtist.count }, -1 do
        delete admin_display_artist_path(artist)
      end

      assert_redirected_to admin_display_artists_path
    end

    test 'destroys empty circle when policy allows it' do
      circle = Circle.create!(name: '削除可能サークル')

      assert_difference -> { Circle.count }, -1 do
        delete admin_circle_path(circle)
      end

      assert_redirected_to admin_circles_path
    end

    test 'shows delete confirmation for empty circles on the show page' do
      circle = Circle.create!(name: '詳細削除確認サークル')

      get admin_circle_path(circle)

      assert_response :success
      assert_select 'form[data-admin-delete-confirmation=?]', 'サークル「詳細削除確認サークル」を削除します。この操作は取り消せません。削除してよろしいですか？'
      assert_select 'dialog.modal[data-admin-delete-confirmation-dialog][aria-describedby="admin-delete-confirmation-message"]'
      assert_select 'p#admin-delete-confirmation-message[data-admin-delete-confirmation-message][aria-live="polite"]'
    end

    test 'does not destroy circle with associated data' do
      assert_no_difference -> { Circle.count } do
        delete admin_circle_path(@circle)
      end

      assert_redirected_to admin_root_path
      follow_redirect!
      assert_select '.admin-flash-alert', text: 'この操作を実行する権限がありません。'
    end

    test 'denies access when policy does not allow the action' do
      get new_admin_original_path

      assert_redirected_to admin_root_path
      follow_redirect!
      assert_select '.admin-flash-alert', text: 'この操作を実行する権限がありません。'
    end

    test 'renders collection action page with description dialog and progress' do
      get operation_admin_dam_songs_path(operation: 'fetch_dam_song')

      assert_response :success
      assert_select 'h1', text: 'DAM楽曲URLから候補を追加'
      assert_select 'section[aria-labelledby="admin-operation-description-heading"] h2#admin-operation-description-heading', text: '説明'
      assert_select 'section[aria-labelledby="admin-operation-execution-heading"] h2#admin-operation-execution-heading', text: '実行'
      assert_select '.admin-operation-description', text: /入力されたDAM楽曲URLから/
      assert_select '.admin-operation-description a[href=?][title=?]', Constants::Karaoke::Dam::SONG_URL, Constants::Karaoke::Dam::SONG_URL, text: /www\.clubdam\.com/
      assert_select '.admin-operation-description a[href=?][target="_blank"][rel="noopener"][aria-label=?]',
                    Constants::Karaoke::Dam::SONG_URL,
                    "#{Constants::Karaoke::Dam::SONG_URL}（新しいタブで開く）"
      assert_select 'form[data-admin-operation-form][data-admin-operation-action="FetchDamSong"]'
      assert_select 'form[data-admin-operation-form][data-admin-operation-label="DAM楽曲URLから候補を追加"][data-admin-operation-resource-label="DAM候補"]'
      assert_select 'form[data-admin-operation-form][data-admin-operation-progress-url]'
      assert_select '.admin-form-label-row label[for$="-dam_song_url"]', text: 'DAM楽曲URL'
      assert_select '.admin-form-label-row .admin-form-requirement', text: '必須'
      assert_select 'input[name="operation_fields[dam_song_url]"][required][data-admin-operation-required-input]'
      assert_select 'input[name="operation_progress_id"]', 1
      assert_select 'dialog[data-admin-operation-dialog][aria-labelledby="admin-operation-confirm-title"]'
      assert_select '#admin-operation-confirm-title[data-admin-operation-dialog-title]', text: 'アクションを実行しますか？'
      assert_select '[data-admin-operation-dialog-message][aria-live="polite"]'
      assert_select '[data-admin-operation-progress][aria-busy="false"]'
      assert_select '[data-admin-operation-progress-announcement][role="status"][aria-live="polite"][aria-atomic="true"]'
      assert_select '[data-admin-operation-progressbar][aria-label="DAM楽曲URLから候補を追加の進捗"][aria-valuemin="0"][aria-valuemax="100"][aria-valuenow="0"]'
      assert_select '[data-admin-operation-progress-percent]', text: '0%'
      assert_select '[data-admin-operation-progress-elapsed]', text: '00:00'
      assert_select '[data-admin-operation-progress-status]', text: '待機中'
      assert_select '.admin-operation-progress-kicker', text: '処理進捗'
      assert_select '.admin-operation-progress-step', text: '入力内容を確認'
      assert_select '.admin-operation-progress-step', text: '外部サイト取得・保存'
      assert_select '.admin-operation-progress-step', text: '結果を反映'
    end

    test 'renders estimated progress metadata for external fetch action' do
      get operation_admin_dam_songs_path(operation: 'fetch_dam_touhou_songs')

      assert_response :success
      assert_select 'h1', text: 'DAM候補一覧を取得'
      assert_select 'form[data-admin-operation-form][data-admin-operation-estimated-seconds="40"]'
      assert_select 'form[data-admin-operation-form][data-admin-operation-async="true"]'
    end

    test 'renders full joysound music post maintenance steps in operation description' do
      get operation_admin_joysound_music_posts_path(operation: 'perform_full_joysound_music_post_maintenance')

      assert_response :success
      assert_select 'h1', text: 'フルメンテナンス'
      assert_select '.admin-operation-description', text: /期限切れクリーンアップ/
      assert_select '.admin-operation-description', text: /楽曲取得/
      assert_select '.admin-operation-description', text: /URL確認/
      assert_select '.admin-operation-description', text: /配信期限更新/
      assert_select '.admin-operation-description', text: /削除・更新を伴います/
      assert_select '.admin-operation-description a[href=?]', Constants::Karaoke::Joysound::SEARCH_URL
      assert_select '.admin-operation-description a[href=?]', Constants::Karaoke::Joysound::MUSIC_POST_BASE_URL
    end

    test 'expired music post cleanup operation renders dry run checkbox' do
      get operation_admin_joysound_music_posts_path(operation: 'cleanup_expired_joysound_music_posts')

      assert_response :success
      assert_select 'h1', text: '期限切れを削除'
      assert_select 'input[type="checkbox"][name="operation_fields[dry_run]"][checked="checked"]'
      assert_select 'input[type="checkbox"][name="operation_fields[dry_run]"][required]', count: 0
      assert_select 'input[type="checkbox"][name="operation_fields[dry_run]"][data-admin-operation-required-input]', count: 0
      assert_select '.admin-checkbox-field', text: /削除せず対象を確認する/
    end

    test 'duplicate song cleanup operation renders a dry run checkbox and impact description' do
      get operation_admin_songs_path(operation: 'reconcile_joysound_song_duplicates')

      assert_response :success
      assert_select 'h1', text: 'うたスキ重複曲を整理'
      assert_select 'input[type="checkbox"][name="operation_fields[dry_run]"][checked="checked"]'
      assert_select '.admin-checkbox-field', text: /削除・更新せず対象件数を確認する/
      assert_select '.admin-operation-description', text: %r{旧アーティストURLが404/410}
    end

    test 'operation progress endpoint returns current progress payload' do
      progress_id = SecureRandom.uuid
      OperationProgress.update!(
        progress_id,
        state: 'running',
        percentage: 42,
        status: '外部サイト取得中',
        label: 'DAM検索結果 2/? ページ目を保存しています',
        detail: '処理済み: 120件',
        current: 120
      )

      get operation_progress_admin_dam_songs_path(operation: 'fetch_dam_touhou_songs', operation_progress_id: progress_id)

      assert_response :success
      payload = response.parsed_body
      assert_equal 'running', payload['state']
      assert_equal 42, payload['percentage']
      assert_equal '外部サイト取得中', payload['status']
      assert_equal '処理済み: 120件', payload['detail']
      assert_equal 120, payload['current']
    end

    test 'operation progress endpoint returns not found for an unknown progress id' do
      progress_id = SecureRandom.uuid

      get operation_progress_admin_dam_songs_path(operation: 'fetch_dam_touhou_songs', operation_progress_id: progress_id)

      assert_response :not_found
      assert_equal 'unknown', response.parsed_body['state']
      assert_equal '状態不明', response.parsed_body['status']
    end

    test 'operation progress endpoint accepts polling params without unpermitted warnings' do
      original_behavior = ActionController::Parameters.action_on_unpermitted_parameters
      ActionController::Parameters.action_on_unpermitted_parameters = :raise
      progress_id = SecureRandom.uuid
      OperationProgress.enqueue!(progress_id, label: '確認中')

      get operation_progress_admin_display_artists_path(operation: 'validate_display_artist_urls', operation_progress_id: progress_id)

      assert_response :success
      assert_equal 'queued', response.parsed_body['state']
    ensure
      ActionController::Parameters.action_on_unpermitted_parameters = original_behavior
    end

    test 'method operation receives progress callback and completes progress' do
      progress_id = SecureRandom.uuid
      fetch = lambda do |progress: nil|
        progress.call(percentage: 55, status: '外部サイト取得中', label: 'DAM検索結果を保存しています')
      end

      original_fetch = DamSong.method(:fetch_dam_touhou_songs)
      DamSong.define_singleton_method(:fetch_dam_touhou_songs, &fetch)
      begin
        perform_enqueued_jobs do
          post operation_admin_dam_songs_path, params: { operation: 'fetch_dam_touhou_songs', operation_progress_id: progress_id }
        end
      ensure
        DamSong.define_singleton_method(:fetch_dam_touhou_songs, &original_fetch)
      end

      assert_redirected_to admin_dam_songs_path
      progress = OperationProgress.read(progress_id)
      assert_equal 'completed', progress[:state]
      assert_equal 100, progress[:percentage]
    end

    test 'dam artist reading operation delegates to dam artist url fetcher' do
      progress_id = SecureRandom.uuid
      called = false
      fetch = lambda do |progress: nil|
        called = true
        progress.call(percentage: 55, status: '外部サイト取得中', label: 'DAMアーティスト読みを取得しています')
      end

      original_fetch = DamArtistUrl.method(:fill_dam_artist_readings)
      DamArtistUrl.define_singleton_method(:fill_dam_artist_readings, &fetch)
      begin
        perform_enqueued_jobs do
          post operation_admin_display_artists_path, params: { operation: 'fetch_dam_artist', operation_progress_id: progress_id }
        end
      ensure
        DamArtistUrl.define_singleton_method(:fill_dam_artist_readings, &original_fetch)
      end

      assert called
      assert_redirected_to admin_display_artists_path
      progress = OperationProgress.read(progress_id)
      assert_equal 'completed', progress[:state]
      assert_equal 100, progress[:percentage]
    end

    test 'async operation json request enqueues operation job and returns queued progress' do
      progress_id = SecureRandom.uuid

      assert_enqueued_with(job: OperationJob, queue: 'admin_operations') do
        post operation_admin_dam_songs_path(format: :json), params: {
          operation: 'fetch_dam_touhou_songs',
          operation_progress_id: progress_id
        }
      end

      assert_response :accepted
      payload = response.parsed_body
      assert_equal 'DAM候補一覧を取得のバックグラウンド処理を開始しました。', payload['message']
      assert_equal 'queued', payload.dig('progress', 'state')
      assert_equal '待機中', payload.dig('progress', 'status')
    end

    test 'async destructive operation preserves dry run option in job params' do
      progress_id = SecureRandom.uuid

      assert_enqueued_with(job: OperationJob, queue: 'admin_operations') do
        post operation_admin_joysound_music_posts_path(format: :json), params: {
          operation: 'cleanup_expired_joysound_music_posts',
          operation_progress_id: progress_id,
          operation_fields: { dry_run: '1' }
        }
      end

      job_args = enqueued_jobs.last.fetch(:args).first
      assert_equal 'joysound_music_post', job_args.fetch('resource_key')
      assert_equal 'cleanup_expired_joysound_music_posts', job_args.fetch('operation_key')
      assert_equal '1', job_args.dig('params', 'operation_fields', 'dry_run')
    end

    test 'joysound touhou operation receives progress callback' do
      progress_id = SecureRandom.uuid
      fetch = lambda do |progress: nil|
        progress.call(percentage: 61, status: '外部サイト取得中', label: 'JOYSOUND東方系検索結果を保存しています')
      end

      original_fetch = JoysoundSong.method(:fetch_joysound_touhou_songs)
      JoysoundSong.define_singleton_method(:fetch_joysound_touhou_songs, &fetch)
      begin
        perform_enqueued_jobs do
          post operation_admin_joysound_songs_path, params: { operation: 'fetch_joysound_touhou_songs', operation_progress_id: progress_id }
        end
      ensure
        JoysoundSong.define_singleton_method(:fetch_joysound_touhou_songs, &original_fetch)
      end

      assert_redirected_to admin_joysound_songs_path
      progress = OperationProgress.read(progress_id)
      assert_equal 'completed', progress[:state]
      assert_equal 100, progress[:percentage]
    end

    test 'handler operation receives progress callback and completes progress' do
      progress_id = SecureRandom.uuid
      runner = lambda do |progress: nil|
        progress.call(percentage: 48, status: 'URL検証中', label: 'アーティストURLを検証しています')
        Admin::OperationRunner::Result.new(message: 'ok', download_data: nil, download_filename: nil, download_content_type: nil, metadata: {})
      end

      original_handler = Admin::Operations::DisplayArtistOperation.instance_method(:validate_display_artist_urls)
      Admin::Operations::DisplayArtistOperation.define_method(:validate_display_artist_urls, &runner)
      begin
        post operation_admin_display_artists_path, params: { operation: 'validate_display_artist_urls', operation_progress_id: progress_id }
      ensure
        Admin::Operations::DisplayArtistOperation.define_method(:validate_display_artist_urls, original_handler)
      end

      assert_redirected_to admin_display_artists_path
      progress = OperationProgress.read(progress_id)
      assert_equal 'completed', progress[:state]
      assert_equal 100, progress[:percentage]
    end

    test 'head request to action page does not execute operation' do
      DisplayArtist.create!(karaoke_type: 'DAM', name: 'Head Safe Orphan', url: 'https://example.com/head-safe-orphan')

      assert_no_difference -> { DisplayArtist.count } do
        head operation_admin_display_artists_path(operation: 'cleanup_orphan_display_artists')
      end

      assert_response :success
    end

    test 'renders member action page with action key' do
      get operation_admin_karaoke_delivery_model_path(@delivery_model, operation: 'move_higher')

      assert_response :success
      assert_select 'h1', text: '上へ移動'
      assert_select 'form[data-admin-operation-form][data-admin-operation-action="MoveHigher"]'
      assert_select 'button[aria-label="上へ移動を実行"][data-admin-operation-submit]'
    end

    test 'requires selected songs for selection-only export operation' do
      post operation_admin_songs_path, params: { operation: 'export_songs' }

      assert_redirected_to admin_songs_path
      follow_redirect!
      assert_select '.admin-flash-alert', text: '対象を選択してください。'
    end

    test 'exports selected songs tsv from operation' do
      other_artist = DisplayArtist.create!(karaoke_type: 'JOYSOUND', name: 'Other Artist', url: 'https://example.com/other-artist')
      other_song = Song.create!(display_artist: other_artist, karaoke_type: 'JOYSOUND', title: 'Other Song', url: 'https://example.com/other-song')

      post operation_admin_songs_path, params: { operation: 'export_songs', selected_ids: [@song.id] }

      assert_response :success
      assert_includes response.body, "DAM\tZUN\tKaraoke Song"
      assert_not_includes response.body, other_song.title
    end

    test 'invalid selected song ids do not broaden export scope' do
      post operation_admin_songs_path, params: { operation: 'export_songs', selected_ids: ['invalid-id'] }

      assert_redirected_to admin_songs_path
      follow_redirect!
      assert_select '.admin-flash-alert', text: '対象を選択してください。'
    end

    test 'imports songs with original songs tsv from operation' do
      another_original_song = OriginalSong.create!(code: '000102', original: @original, title: 'ほおずきみたいに紅い魂', composer: 'ZUN', track_number: 2)
      upload = Rack::Test::UploadedFile.new(import_tsv_path(another_original_song), 'text/tab-separated-values')

      post operation_admin_songs_path, params: {
        operation: operation_index(:song, :import_songs_with_original_songs),
        operation_fields: { tsv_file: upload }
      }

      assert_redirected_to admin_songs_path
      @song.reload
      assert_equal [another_original_song], @song.original_songs.to_a
      assert_equal 'https://youtube.example/new', @song.youtube_url
    end

    test 'runs url input operation' do
      captured_url = nil
      with_stubbed_class_method(DamSong, :fetch_dam_song, ->(url) { captured_url = url }) do
        perform_enqueued_jobs do
          post operation_admin_dam_songs_path, params: {
            operation: operation_index(:dam_song, :fetch_dam_song),
            operation_fields: { dam_song_url: Constants::Karaoke::Dam::SONG_URL }
          }
        end
      end

      assert_redirected_to admin_dam_songs_path
      assert_equal Constants::Karaoke::Dam::SONG_URL, captured_url
    end

    test 'downloads invalid display artists tsv from validate operation' do
      result = {
        checked: 1,
        invalid: 1,
        deleted: 0,
        invalid_records: [{ id: @display_artist.id, name: @display_artist.name, karaoke_type: @display_artist.karaoke_type, url: @display_artist.url }],
        deleted_records: [],
        errors: []
      }
      validator = Struct.new(:result) do
        def validate_all = result
      end.new(result)

      with_stubbed_class_method(DisplayArtistUrlValidator, :new, lambda { |delete_invalid:, progress: nil|
        flunk('delete_invalid should be false') if delete_invalid
        progress&.call(percentage: 25, status: 'URL検証中', label: '検証中')

        validator
      }) do
        post operation_admin_display_artists_path, params: { operation: operation_index(:display_artist, :validate_display_artist_urls) }
      end

      assert_response :success
      assert_includes response.headers['Content-Disposition'], 'invalid_display_artists.tsv'
      assert_includes response.body, "id\tname\tkaraoke_type\turl"
      assert_includes response.body, @display_artist.url
    end

    test 'downloads deleted orphan display artists tsv from cleanup operation' do
      orphan = DisplayArtist.create!(karaoke_type: 'DAM', name: 'Orphan', url: 'https://example.com/orphan')

      assert_difference -> { DisplayArtist.count }, -1 do
        post operation_admin_display_artists_path, params: {
          operation: operation_index(:display_artist, :cleanup_orphan_display_artists),
          operation_fields: { export_tsv: '1' }
        }
      end

      assert_response :success
      assert_includes response.headers['Content-Disposition'], 'deleted_orphan_display_artists.tsv'
      assert_includes response.body, orphan.id
    end

    test 'previews orphan display artist cleanup without deleting records' do
      orphan = DisplayArtist.create!(karaoke_type: 'DAM', name: 'Preview Orphan', url: 'https://example.com/preview-orphan')

      assert_no_difference -> { DisplayArtist.count } do
        post operation_admin_display_artists_path, params: {
          operation: operation_index(:display_artist, :cleanup_orphan_display_artists),
          operation_fields: { dry_run: '1', export_tsv: '1' }
        }
      end

      assert_response :success
      assert_includes response.headers['Content-Disposition'], 'preview_deleted_orphan_display_artists.tsv'
      assert_includes response.body, orphan.id
      assert DisplayArtist.exists?(orphan.id)
    end

    test 'cleanup orphan display artists can skip tsv output' do
      DisplayArtist.create!(karaoke_type: 'DAM', name: 'Orphan Without TSV', url: 'https://example.com/orphan-without-tsv')

      assert_difference -> { DisplayArtist.count }, -1 do
        post operation_admin_display_artists_path, params: {
          operation: operation_index(:display_artist, :cleanup_orphan_display_artists),
          operation_fields: { export_tsv: '0' }
        }
      end

      assert_redirected_to admin_display_artists_path
      follow_redirect!
      assert_select '.admin-flash-notice', text: /TSVは出力していません/
    end

    test 'passes dry run option to invalid display artist cleanup' do
      result = {
        checked: 1,
        invalid: 1,
        deleted: 1,
        invalid_records: [],
        deleted_records: [{ id: @display_artist.id, name: @display_artist.name, karaoke_type: @display_artist.karaoke_type, url: @display_artist.url }],
        errors: []
      }
      validator = Struct.new(:result) do
        def validate_all = result
      end.new(result)
      captured_delete_invalid = nil
      captured_dry_run = nil

      with_stubbed_class_method(DisplayArtistUrlValidator, :new, lambda { |delete_invalid:, dry_run:, progress: nil|
        captured_delete_invalid = delete_invalid
        captured_dry_run = dry_run
        progress&.call(percentage: 25, status: 'URL検証中', label: '検証中')
        validator
      }) do
        post operation_admin_display_artists_path, params: {
          operation: 'cleanup_invalid_display_artists',
          operation_fields: { dry_run: '1' }
        }
      end

      assert_response :success
      assert captured_delete_invalid
      assert captured_dry_run
      assert_includes response.headers['Content-Disposition'], 'preview_deleted_display_artists.tsv'
      assert_includes response.body, @display_artist.url
    end

    test 'runs joysound music post maintenance operation through service' do
      maintenance_result = {
        cleanup: { deleted: 1, errors: [] },
        fetch: { fetched: 2, errors: [] },
        refresh: { deleted: 3, errors: [] },
        update_deadlines: { updated: 4, errors: [] }
      }
      manager = Struct.new(:result) do
        def perform_full_maintenance(progress: nil)
          progress&.call(percentage: 50, status: 'メンテナンス中', label: '実行中')
          result
        end
      end.new(maintenance_result)

      with_stubbed_class_method(JoysoundMusicPostManager, :new, -> { manager }) do
        perform_enqueued_jobs do
          post operation_admin_joysound_music_posts_path, params: {
            operation: operation_index(:joysound_music_post, :perform_full_joysound_music_post_maintenance)
          }
        end
      end

      assert_redirected_to admin_joysound_music_posts_path
      follow_redirect!
      assert_select '.admin-flash-notice', text: /フルメンテナンスのバックグラウンド処理を開始しました/
    end

    test 'rejects invalid url input operation' do
      progress_id = SecureRandom.uuid
      perform_enqueued_jobs do
        post operation_admin_dam_songs_path, params: {
          operation: operation_index(:dam_song, :fetch_dam_song),
          operation_progress_id: progress_id,
          operation_fields: { dam_song_url: 'https://example.com/not-dam' }
        }
      end

      assert_redirected_to admin_dam_songs_path
      progress = OperationProgress.read(progress_id)
      assert_equal 'failed', progress[:state]
      assert_equal 'DAMの楽曲URLではありません。', progress[:detail]
    end

    private

    def with_cache_store(store)
      original_cache = Rails.cache
      Rails.cache = store
      yield
    ensure
      store.clear
      Rails.cache = original_cache
    end

    def operation_index(resource_key, handler)
      ResourceRegistry.fetch(resource_key).operations.index { |operation| operation.handler == handler }
    end

    def with_admin_basic_auth(username:, password:)
      username_env = Admin::BaseController::BASIC_AUTH_USERNAME_ENV
      password_env = Admin::BaseController::BASIC_AUTH_PASSWORD_ENV
      original_username = ENV.fetch(username_env, nil)
      original_password = ENV.fetch(password_env, nil)
      ENV[username_env] = username
      ENV[password_env] = password
      yield
    ensure
      restore_env(username_env, original_username)
      restore_env(password_env, original_password)
    end

    def restore_env(key, value)
      if value.nil?
        ENV.delete(key)
      else
        ENV[key] = value
      end
    end

    def basic_auth_headers(username, password)
      {
        'Authorization' => ActionController::HttpAuthentication::Basic.encode_credentials(username, password)
      }
    end

    def import_tsv_path(original_song)
      path = Rails.root.join("tmp/songs_#{SecureRandom.hex(8)}.tsv")
      File.write(path, [
        "id\tkaraoke_type\tdisplay_artist_name\ttitle\toriginal_songs\tyoutube_url\tnicovideo_url\tapple_music_url\tyoutube_music_url\tspotify_url\tline_music_url",
        "#{@song.id}\tDAM\tZUN\tKaraoke Song\t#{original_song.title}\thttps://youtube.example/new\t\t\t\t\t"
      ].join("\n"))
      path
    end

    def with_stubbed_class_method(klass, method_name, replacement)
      original = klass.method(method_name)
      klass.define_singleton_method(method_name, &replacement)
      yield
    ensure
      klass.define_singleton_method(method_name) do |*args, **kwargs, &block|
        original.call(*args, **kwargs, &block)
      end
    end

    # test/test_helper.rb wraps Prosopite.scan/finish around the whole test method, but the
    # tests above deliberately issue many independent page requests in a single test. Without
    # this, Prosopite treats those unrelated requests as one N+1 because they share an
    # identical query shape (e.g. the same ChangeLog lookup for different records). Re-scoping
    # each request to its own scan window mirrors Prosopite::Middleware::Rack, which already
    # scopes real traffic per request in development (config/environments/development.rb), so
    # this only affects detection granularity in this test, not application behavior.
    def with_request_scoped_prosopite_scan
      Prosopite.finish
      Prosopite.scan
      yield
    ensure
      Prosopite.finish
    end

    def capture_sql
      statements = []
      subscriber = ActiveSupport::Notifications.subscribe('sql.active_record') do |*args|
        payload = args.last
        next if payload[:name].in?(%w[SCHEMA TRANSACTION])

        statements << payload[:sql].squish
      end
      yield
      statements
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber) if subscriber
    end

    def resource_records
      {
        ResourceRegistry.fetch(:original) => @original,
        ResourceRegistry.fetch(:original_song) => @original_song,
        ResourceRegistry.fetch(:karaoke_delivery_model) => @delivery_model,
        ResourceRegistry.fetch(:circle) => @circle,
        ResourceRegistry.fetch(:song) => @song,
        ResourceRegistry.fetch(:display_artist) => @display_artist,
        ResourceRegistry.fetch(:dam_song) => @dam_song,
        ResourceRegistry.fetch(:dam_artist_url) => @dam_artist_url,
        ResourceRegistry.fetch(:joysound_song) => @joysound_song,
        ResourceRegistry.fetch(:joysound_music_post) => @joysound_music_post,
        ResourceRegistry.fetch(:song_with_dam_ouchikaraoke) => @dam_ouchikaraoke,
        ResourceRegistry.fetch(:song_with_joysound_utasuki) => @joysound_utasuki
      }
    end
  end
end
