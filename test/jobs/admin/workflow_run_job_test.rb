require 'test_helper'
require 'stringio'

module Admin
  class WorkflowRunJobTest < ActiveJob::TestCase
    FakeRunnerResult = Data.define(:message, :download_data, :download_filename, :download_content_type, :metadata)

    test 'repeatable steps run until no new records are added' do
      run_id = SecureRandom.uuid
      workflow = WorkflowDefinition.fetch('dam')
      WorkflowRunProgress.create!(run_id, workflow:)
      calls = Hash.new(0)

      fake_runner = lambda do |operation_key, progress_id|
        calls[operation_key] += 1
        detail = if operation_key == 'fetch_dam_touhou_songs' && calls[operation_key] == 1
                   'DB変更: DAM候補一覧 追加2件'
                 else
                   '変更なし（追加・更新・削除はありません）'
                 end
        OperationProgress.complete!(progress_id, label: "#{operation_key}完了", detail:)
        FakeRunnerResult.new("#{operation_key}完了", nil, nil, nil, { change_summary: { created_count: detail.include?('追加2件') ? 2 : 0 } })
      end

      stub_operation_runner(fake_runner) do
        WorkflowRunJob.perform_now(workflow_key: 'dam', progress_id: run_id)
      end

      payload = WorkflowRunProgress.read(run_id)
      fetch_step = payload.dig(:workflow, :steps).find { |step| step[:operation_key] == 'fetch_dam_touhou_songs' }

      assert_equal 'completed', payload[:state]
      assert_equal 2, calls['fetch_dam_touhou_songs']
      assert_equal 1, calls['fetch_dam_artist']
      assert_equal 1, calls['fetch_dam_songs']
      assert_equal 2, fetch_step[:attempt]
      assert_equal 2, fetch_step[:attempts].size
      assert_includes fetch_step[:attempts].first[:detail], '追加2件'
      assert_includes payload.dig(:workflow, :result_steps).pluck(:label), 'DAM候補一覧を取得'
    end

    test 'repeatable steps stop at max attempts while additions continue' do
      run_id = SecureRandom.uuid
      workflow = WorkflowDefinition.fetch('dam')
      WorkflowRunProgress.create!(run_id, workflow:)
      calls = Hash.new(0)

      fake_runner = lambda do |operation_key, progress_id|
        calls[operation_key] += 1
        OperationProgress.complete!(progress_id, label: "#{operation_key}完了", detail: 'DB変更: DAM候補一覧 追加1件')
        FakeRunnerResult.new("#{operation_key}完了", nil, nil, nil, { change_summary: { created_count: 1 } })
      end

      stub_operation_runner(fake_runner) do
        WorkflowRunJob.perform_now(workflow_key: 'dam', progress_id: run_id)
      end

      payload = WorkflowRunProgress.read(run_id)
      fetch_step = payload.dig(:workflow, :steps).find { |step| step[:operation_key] == 'fetch_dam_touhou_songs' }

      assert_equal 3, calls['fetch_dam_touhou_songs']
      assert_equal 3, fetch_step[:attempt]
      assert_equal 3, fetch_step[:attempts].size
    end

    test 'repeatable steps prefer structured metadata over detail text' do
      run_id = SecureRandom.uuid
      workflow = WorkflowDefinition.fetch('dam')
      WorkflowRunProgress.create!(run_id, workflow:)
      calls = Hash.new(0)

      fake_runner = lambda do |operation_key, progress_id|
        calls[operation_key] += 1
        OperationProgress.complete!(progress_id, label: "#{operation_key}完了", detail: 'DB変更: DAM候補一覧 追加99件')
        FakeRunnerResult.new("#{operation_key}完了", nil, nil, nil, { change_summary: { created_count: 0 } })
      end

      stub_operation_runner(fake_runner) do
        WorkflowRunJob.perform_now(workflow_key: 'dam', progress_id: run_id)
      end

      assert_equal 1, calls['fetch_dam_touhou_songs']
    end

    test 'each lane counts only the changes of its own karaoke type' do
      run_id = SecureRandom.uuid
      WorkflowRunProgress.create!(run_id, workflow: WorkflowDefinition.fetch('full'))
      karaoke_types = Concurrent::Map.new

      fake_runner = lambda do |operation_key, progress_id, karaoke_type|
        karaoke_types[operation_key] = karaoke_type
        OperationProgress.complete!(progress_id, label: "#{operation_key}完了", detail: '変更なし（追加・更新・削除はありません）')
        FakeRunnerResult.new("#{operation_key}完了", nil, nil, nil, { change_summary: { created_count: 0 } })
      end

      stub_operation_runner(fake_runner) { WorkflowRunJob.perform_now(workflow_key: 'full', progress_id: run_id) }

      assert_equal 'DAM', karaoke_types['fetch_dam_touhou_songs']
      assert_equal 'JOYSOUND', karaoke_types['fetch_joysound_touhou_songs']
      assert_equal 'JOYSOUND(うたスキ)', karaoke_types['fetch_music_post']
    end

    test 'logs workflow and step context' do
      run_id = SecureRandom.uuid
      workflow = WorkflowDefinition.fetch('dam')
      WorkflowRunProgress.create!(run_id, workflow:)
      log_output = StringIO.new

      fake_runner = lambda do |operation_key, progress_id|
        OperationProgress.complete!(progress_id, label: "#{operation_key}完了", detail: '変更なし（追加・更新・削除はありません）')
        FakeRunnerResult.new("#{operation_key}完了", nil, nil, nil, { change_summary: { created_count: 0 } })
      end

      with_logger(ActiveSupport::Logger.new(log_output)) do
        stub_operation_runner(fake_runner) do
          WorkflowRunJob.perform_now(workflow_key: 'dam', progress_id: run_id, actor_name: 'Workflow tester')
        end
      end

      logs = log_output.string
      assert_includes logs, "Admin::WorkflowRunJob started workflow=dam progress_id=#{run_id}"
      assert_includes logs, 'actor=Workflow tester'
      assert_includes logs, 'Admin::WorkflowRunJob step started'
      assert_includes logs, 'resource=dam_song operation=fetch_dam_touhou_songs attempt=1'
      assert_includes logs, 'operation_field_keys=- param_keys=-'
      assert_includes logs, 'Admin::WorkflowRunJob step completed'
      assert_includes logs, "Admin::WorkflowRunJob completed workflow=dam progress_id=#{run_id}"
    end

    private

    def with_logger(logger)
      original_logger = Rails.logger
      Rails.logger = logger
      yield
    ensure
      Rails.logger = original_logger
    end

    test 'records each lane result with song changes counted by karaoke type' do
      run_id = SecureRandom.uuid
      WorkflowRunProgress.create!(run_id, workflow: WorkflowDefinition.fetch('dam'))
      dam_artist = create_display_artist(karaoke_type: 'DAM')
      joysound_artist = create_display_artist(karaoke_type: 'JOYSOUND')

      fake_runner = lambda do |operation_key, progress_id|
        if operation_key == 'fetch_dam_songs'
          create_song(display_artist: dam_artist)
          create_song(display_artist: joysound_artist) # 他レーンの増減はこのレーンに数えない
          OperationProgress.update!(progress_id, failure_summary: { failed_count: 3, stopped: false, failures: [] })
        end
        OperationProgress.complete!(progress_id, label: "#{operation_key}完了", detail: '変更なし（追加・更新・削除はありません）')
        FakeRunnerResult.new("#{operation_key}完了", nil, nil, nil, { change_summary: { created_count: 0 } })
      end

      stub_operation_runner(fake_runner) do
        WorkflowRunJob.perform_now(workflow_key: 'dam', progress_id: run_id)
      end

      record = OperationProgress::Record.find(run_id)
      lane = record.result.dig('lanes', 'dam')
      fetch_step = WorkflowRunProgress.read(run_id).dig(:workflow, :steps).find { |step| step[:operation_key] == 'fetch_dam_songs' }

      assert_equal 'workflow:dam', record.operation_key
      assert_equal 'partial', record.state
      assert_not_nil record.finished_at
      assert_equal 'partial', lane['state']
      assert_equal 1, lane['created_count']
      assert_equal 3, lane['failed_count']
      assert_equal ['DAM候補を配信曲へ登録'], lane['failed_steps'].pluck('label')
      assert_equal 3, fetch_step[:failed_count]
    end

    test 'records the lane as failed when a step raises' do
      run_id = SecureRandom.uuid
      WorkflowRunProgress.create!(run_id, workflow: WorkflowDefinition.fetch('dam'))

      fake_runner = lambda do |operation_key, progress_id|
        raise 'DAM に接続できません' if operation_key == 'fetch_dam_songs'

        OperationProgress.complete!(progress_id, label: "#{operation_key}完了", detail: '変更なし（追加・更新・削除はありません）')
        FakeRunnerResult.new("#{operation_key}完了", nil, nil, nil, { change_summary: { created_count: 0 } })
      end

      stub_operation_runner(fake_runner) do
        assert_raises(RuntimeError) { WorkflowRunJob.perform_now(workflow_key: 'dam', progress_id: run_id) }
      end

      record = OperationProgress::Record.find(run_id)

      assert_equal 'failed', record.state
      assert_equal 'failed', record.result.dig('lanes', 'dam', 'state')
      assert_includes record.result.dig('lanes', 'dam', 'error'), 'DAM に接続できません'
    end

    # 並列の段で JOYSOUND が先に落ちても、DAM が終わってレーンの記録を残すまで待ってから、全体を失敗にする
    test 'a parallel stage waits for every lane before failing' do
      run_id = SecureRandom.uuid
      WorkflowRunProgress.create!(run_id, workflow: WorkflowDefinition.fetch('full'))

      fake_runner = lambda do |operation_key, progress_id|
        raise 'JOYSOUND に接続できません' if operation_key == 'fetch_joysound_touhou_songs'

        sleep 0.2 if operation_key == 'fetch_dam_songs' # JOYSOUND が落ちたあとも、DAM はまだ動いている
        OperationProgress.complete!(progress_id, label: "#{operation_key}完了", detail: '変更なし（追加・更新・削除はありません）')
        FakeRunnerResult.new("#{operation_key}完了", nil, nil, nil, { change_summary: { created_count: 0 } })
      end

      stub_operation_runner(fake_runner) do
        assert_raises(RuntimeError) { WorkflowRunJob.perform_now(workflow_key: 'full', progress_id: run_id) }
      end

      lanes = OperationProgress::Record.find(run_id).result['lanes']

      assert_equal 'failed', lanes.dig('joysound', 'state')
      assert_equal 'completed', lanes.dig('dam', 'state'), 'DAM のレーンが終わる前にジョブが失敗した'
    end

    # 1 つの手順が長くても、動いている間は実行の行の更新時刻が進み、保持時間を過ぎて「中断」にならない
    test 'a long step keeps the run marked as active' do
      run_id = SecureRandom.uuid
      WorkflowRunProgress.create!(run_id, workflow: WorkflowDefinition.fetch('dam'))
      active_id = nil

      fake_runner = lambda do |operation_key, progress_id|
        if operation_key == 'fetch_dam_songs'
          # 保持時間より前に戻しておき、手順の途中で進むのを待つ。戻した直後の状態は、見る前に次の更新が入ることがあるので確かめない
          OperationProgress::Record.where(id: run_id).update_all(updated_at: 3.hours.ago) # rubocop:disable Rails/SkipsModelValidations
          deadline = 5.seconds.from_now
          sleep 0.01 until (active_id = OperationHistory.active_workflow_run&.id) || Time.current > deadline
        end
        OperationProgress.complete!(progress_id, label: "#{operation_key}完了", detail: '変更なし（追加・更新・削除はありません）')
        FakeRunnerResult.new("#{operation_key}完了", nil, nil, nil, { change_summary: { created_count: 0 } })
      end

      interval = WorkflowRunJob.heartbeat_interval
      WorkflowRunJob.heartbeat_interval = 0.05
      begin
        Prosopite.pause { stub_operation_runner(fake_runner) { WorkflowRunJob.perform_now(workflow_key: 'dam', progress_id: run_id) } }
      ensure
        WorkflowRunJob.heartbeat_interval = interval
      end

      assert_equal run_id, active_id, '手順の途中で更新時刻が進んでいない'
    end

    def stub_operation_runner(fake_runner)
      original_new = OperationRunner.method(:new)
      OperationRunner.define_singleton_method(:new) do |operation:, params:, karaoke_type: nil, **_unused|
        runner = Object.new
        runner.define_singleton_method(:run) do
          arguments = [operation.key, params[:operation_progress_id], karaoke_type]
          fake_runner.call(*arguments.first(fake_runner.arity))
        end
        runner
      end
      yield
    ensure
      OperationRunner.define_singleton_method(:new, original_new)
    end
  end
end
