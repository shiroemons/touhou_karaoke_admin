require 'test_helper'

module Admin
  class WorkflowControllerTest < ActionDispatch::IntegrationTest
    DEADLINE_METRICS = %i[expired_music_posts music_posts_within_30_days].freeze

    # 配信期限は「期限切れ」「残り30日以内」と、どちらにも入らないものを用意し、絞り込みが効かないと件数がずれるようにする
    setup do
      artist = create_display_artist(karaoke_type: 'DAM')
      create_song(display_artist: artist)
      create_song(display_artist: artist).original_songs << create_original_song

      today = DeliveryDeadlineWindows.current_date
      { 'expired' => today - 3, 'soon' => today + 10, 'later' => today + 45 }.each do |name, deadline|
        JoysoundMusicPost.create!(title: name, artist: 'ZUN', producer: 'テスト', delivery_deadline_on: deadline, url: "https://example.com/mp/#{name}")
      end
    end

    test 'update screen uses the new layout and is reached with Turbo from the menu' do
      get admin_workflow_path

      assert_response :success
      assert_select 'title', '更新 | 東方カラオケ管理'
      assert_select 'h1', '更新'
      assert_select '[data-admin-nav-item="workflow"][aria-current="page"]'
      assert_select '[data-admin-nav-item="workflow"][data-turbo]', count: 0
    end

    test 'without any record the screen offers the full update and every lane' do
      get admin_workflow_path

      assert_select '[data-admin-workflow-full]', text: /前回の記録はありません/
      # 全体更新は外部サイトへアクセスするので、確認してから実行する（admin_next が読み込む Turbo の確認）
      assert_confirmation_prompt "form[action='#{admin_run_workflow_path('full')}'] button", '全体更新を実行しますか？'
      assert_select '#admin-confirm[closedby="any"] button[value="cancel"][autofocus]'
      OperationHistory::LANE_KEYS.each do |lane_key|
        assert_select "[data-admin-workflow-lane=\"#{lane_key}\"]" do
          assert_select '[data-admin-status="pending"]', text: /記録なし/
          assert_select "form[action='#{admin_run_workflow_path(lane_key)}'] button[data-turbo-confirm]", text: 'このレーンだけ実行'
          # スマホではボタンを最後の行に置く（エラーや配信期限の行が、状態の行から離れないように）
          assert_select "form.order-1[class~='md:order-none'][action='#{admin_run_workflow_path(lane_key)}']"
          assert_select 'details[data-admin-workflow-steps] [data-admin-step]', WorkflowDefinition.lane(lane_key).steps.size
        end
      end
      assert_select '[data-admin-workflow-progress]', count: 0
      assert_select '[data-admin-workflow-after]', count: 0
    end

    test 'the last full update shows its result, duration and counts' do
      record_full_update(finished_at: 2.days.ago)

      get admin_workflow_path

      assert_select '[data-admin-workflow-full-last]' do
        assert_select '[data-admin-status="completed"]'
        assert_select 'time[datetime]'
        assert_select 'span', text: '所要 38分'
        assert_select 'span', text: '追加 6・更新 15・削除 3'
      end
      assert_select '[data-admin-workflow-lane="dam"] [data-admin-status="completed"]'
      assert_select '[data-admin-workflow-lane="dam"] [data-admin-step="dam_song:fetch_dam_touhou_songs"][data-admin-step-state="completed"]', text: /前回：DB変更: dam_song:fetch_dam_touhou_songs/
      assert_select 'a', text: '再実行', count: 0
    end

    test 'a step that failed for some items is pointed out and can be run again on its own' do
      record_full_update(partial_step: 'song:fetch_dam_songs')

      get admin_workflow_path

      assert_select '[data-admin-workflow-lane="dam"]' do
        assert_select '[data-admin-status="partial"]'
        assert_select 'p', text: '手順3で3件失敗'
        assert_select '[data-admin-step="song:fetch_dam_songs"][data-admin-step-state="partial"]' do
          assert_select 'a[href=?]:not([data-turbo])[aria-label=?]', operation_admin_songs_path(operation: 'fetch_dam_songs'), 'DAM候補を配信曲へ登録を再実行', text: '再実行'
        end
      end
      assert_select '[data-admin-workflow-lane="joysound"] a', text: '再実行', count: 0
    end

    test 'while an update runs, a failed step does not offer running it again' do
      record_full_update(partial_step: 'song:fetch_dam_songs')
      WorkflowRunProgress.create!(SecureRandom.uuid, workflow: WorkflowDefinition.fetch('dam'))

      get admin_workflow_path

      assert_select '[data-admin-step="song:fetch_dam_songs"][data-admin-step-state="partial"]'
      assert_select 'a', text: '再実行', count: 0
    end

    test 'after a successful update the screen lists the manual work and the Algolia step' do
      record_full_update

      get admin_workflow_path

      assert_select '[data-admin-workflow-after]' do
        assert_select '[data-admin-task="original_missing"] a[data-admin-pc-only][href=?]', admin_karaoke_song_bulk_edit_path
        assert_select 'code', 'task export-for-algolia'
      end
    end

    test 'a running update shows its progress and blocks new runs' do
      run_id = SecureRandom.uuid
      WorkflowRunProgress.create!(run_id, workflow: WorkflowDefinition.fetch('dam'))

      get admin_workflow_path

      assert_select '[data-admin-workflow-progress] [data-controller="progress-poll"][data-progress-poll-url-value=?]',
                    admin_workflow_progress_path('dam', run_id:) do
        assert_select '[role="status"]', text: %r{DAMを開始待ちです。DAMは手順1/3}
        assert_select "turbo-frame#admin-progress-#{run_id}[target=\"_top\"] [data-admin-progress=\"queued\"]"
        assert_select 'progress[value="0"][max="100"][aria-labelledby]'
        assert_select '[data-admin-progress-lane="dam"]', text: %r{手順1/3：DAM候補一覧を取得}
        # 手順の記録（JSON）を文として出さない
        assert_select '[data-admin-progress-detail]', 0
      end
      assert_not_includes response.body, '&quot;workflow_key&quot;'
      assert_select "form[action='#{admin_run_workflow_path('full')}'] button[disabled]"
      assert_select "form[action='#{admin_run_workflow_path('dam')}'] button[disabled]"
    end

    test 'while the full update runs, its panel keeps showing the previous one' do
      record_full_update(finished_at: 3.days.ago)
      WorkflowRunProgress.create!(SecureRandom.uuid, workflow: WorkflowDefinition.fetch('full'))

      get admin_workflow_path

      assert_select '[data-admin-workflow-progress] [data-admin-progress="queued"]'
      assert_select '[data-admin-workflow-full-last]', text: /所要 38分/ do
        assert_select '[data-admin-status="completed"]'
      end
    end

    # 1 テストで複数の一覧を開くと、別々のリクエストの同じ問い合わせが N+1 と判定されるので、件数ごとに分ける
    DEADLINE_METRICS.each do |key|
      test "music post #{key} count matches the list it links to" do
        get admin_workflow_path
        link = css_select("[data-admin-workflow-lane=\"music_post\"] [data-admin-workflow-lane-notes] [data-admin-metric=\"#{key}\"]").first
        count = link['data-admin-count']

        assert_equal '1', count

        get link['href']

        assert_response :success
        assert_select '[data-admin-list-count=?]', count
      end
    end

    test 'update screen stays within its query budget' do
      record_full_update

      statements = capture_sql_statements { get admin_workflow_path }

      assert_response :success
      assert_operator statements.size, :<=, 20, statements.join("\n")
    end

    test 'the old per-workflow pages lead to the update screen' do
      get admin_workflow_steps_path('dam', run_id: SecureRandom.uuid)

      assert_redirected_to admin_workflow_path
    end

    test 'running a workflow enqueues the job and returns to the update screen' do
      assert_enqueued_with(job: WorkflowRunJob, queue: 'admin_operations') do
        post admin_run_workflow_path('dam')
      end

      assert_redirected_to admin_workflow_path
      assert_response :see_other
      assert_equal 'DAMを開始しました。', flash[:notice]
      run = OperationHistory.active_workflow_run
      assert_equal 'workflow:dam', run.operation_key
      assert_equal 3, WorkflowRunProgress.read(run.id).dig(:workflow, :total_steps)
    end

    test 'running a workflow that overlaps an active run does not start another' do
      WorkflowRunProgress.create!(SecureRandom.uuid, workflow: WorkflowDefinition.fetch('full'))

      assert_no_enqueued_jobs do
        post admin_run_workflow_path('dam')
      end

      assert_redirected_to admin_workflow_path
      assert_equal '全体更新を実行中のため、新しい実行は開始しませんでした。', flash[:alert]
    end

    test 'unknown workflows are not found' do
      post admin_run_workflow_path('common')

      assert_response :not_found
    end

    test 'progress returns the frame for the new screen' do
      run_id = SecureRandom.uuid
      WorkflowRunProgress.create!(run_id, workflow: WorkflowDefinition.fetch('full'))

      statements = capture_sql_statements do
        get admin_workflow_progress_path('full', run_id:), headers: { 'Turbo-Frame' => "admin-progress-#{run_id}" }
      end

      assert_response :success
      assert_select "turbo-frame#admin-progress-#{run_id} [data-admin-progress=\"queued\"]" do
        assert_select '[data-admin-progress-lane]', 3
        assert_select '[data-admin-progress-detail]', 0
      end
      assert_not_includes response.body, '&quot;workflow_key&quot;', '読み直しでも手順の記録（JSON）を文として出さない'
      assert_not_includes response.body, '<body', 'frame の応答にはレイアウトを付けない'
      assert_empty statements.grep(/COUNT\(/i), '進捗の読み直しで件数を数えてはいけない'
      assert_operator statements.size, :<=, 3, statements.join("\n")
    end

    test 'progress for an unknown run stops polling instead of failing' do
      run_id = SecureRandom.uuid

      get admin_workflow_progress_path('dam', run_id:)

      assert_response :success
      assert_select "turbo-frame#admin-progress-#{run_id} [data-admin-progress=\"unknown\"]", text: /処理状態を取得できません/
    end

    # JSON の口は消した。拡張子つきの呼び出しは、テンプレートを探して 500 にならず、ルートで断る
    test 'progress no longer answers with another format' do
      get "/admin/workflow/dam/progress.json?run_id=#{SecureRandom.uuid}"

      assert_response :not_found
    end

    test 'workflow progress keeps step detail after lifecycle updates' do
      run_id = SecureRandom.uuid
      workflow = WorkflowDefinition.fetch('music_post')
      WorkflowRunProgress.create!(run_id, workflow:)
      WorkflowRunProgress.start!(run_id, workflow:)
      child_progress_id = SecureRandom.uuid
      WorkflowRunProgress.mark_step!(run_id, 'music_post:music_post:joysound_music_post:fetch_music_post', status: 'running', progress_id: child_progress_id)
      OperationProgress.update!(child_progress_id, state: 'running', percentage: 42, status: '取得中', label: 'ミュージックポスト一覧を取得しています')

      payload = WorkflowRunProgress.read(run_id)

      assert_equal 'running', payload[:state]
      assert_equal 6, payload.dig(:workflow, :steps).size
      assert_equal 'ミュージックポスト一覧を取得', payload.dig(:workflow, :current_step, :label)
      assert_equal 6, payload[:percentage]
    end

    private

    # 全体更新の記録を、手順ごとの結果つきで作る。partial_step を渡すと、DAM のその手順を「3件失敗」にする。
    # 手順ごとに記録を書き足すのはジョブと同じ書き方なので、ここでは N+1 の検出を止める
    def record_full_update(finished_at: 1.day.ago, partial_step: nil)
      Prosopite.pause { write_full_update(finished_at, partial_step) }
    end

    def write_full_update(finished_at, partial_step)
      run_id = SecureRandom.uuid
      workflow = WorkflowDefinition.fetch('full')
      WorkflowRunProgress.create!(run_id, workflow:)
      workflow.stages.each do |stage|
        stage.branches.each do |branch|
          failed_steps = []
          branch.steps.each do |step|
            step_key = "#{stage.key}:#{branch.key}:#{step.key}"
            failed_count = branch.key == 'dam' && step.key == partial_step ? 3 : 0
            failed_steps << { 'key' => step_key, 'label' => step.key, 'failed_count' => 3, 'stopped' => false } if failed_count.positive?
            WorkflowRunProgress.mark_step!(run_id, step_key, status: 'completed', detail: "DB変更: #{step.key}", failed_count:, stopped: false)
          end
          WorkflowRunProgress.record_lane!(run_id, branch.key, {
                                             'state' => failed_steps.any? ? 'partial' : 'completed', 'finished_at' => finished_at.iso8601,
                                             'created_count' => 2, 'updated_count' => 5, 'deleted_count' => 1,
                                             'failed_count' => failed_steps.sum { |item| item['failed_count'] }, 'failed_steps' => failed_steps
                                           })
        end
      end
      # 手順を書き足すたびに更新時刻が今になるので、終わった時刻と所要時間（38 分）を指定し直す
      OperationProgress::Record.find(run_id).update!(state: 'completed', status: '完了', percentage: 100, finished_at:,
                                                     created_at: finished_at - 38.minutes, updated_at: finished_at)
    end
  end
end
