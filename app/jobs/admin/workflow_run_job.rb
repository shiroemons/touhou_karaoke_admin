# frozen_string_literal: true

module Admin
  class WorkflowRunJob < ApplicationJob
    queue_as :admin_operations

    # 実行中の目印として、実行の行の更新時刻を進める間隔（テストでは短くする）
    class_attribute :heartbeat_interval, default: 1.minute

    def perform(workflow_key:, progress_id:, actor_name: nil)
      workflow = WorkflowDefinition.fetch(workflow_key)
      actor = OperationLogContext.actor_name(actor_name)
      Rails.logger.info("Admin::WorkflowRunJob started workflow=#{workflow.key} progress_id=#{progress_id} actor=#{actor}")
      WorkflowRunProgress.start!(progress_id, workflow:)

      with_heartbeat(progress_id) do
        workflow.stages.each do |stage|
          # 段ごとに進捗の行を書き換える。段の数だけ順に起きる独立した書き込みで、N+1 の是正対象ではない（下の手順と同じ）
          NPlusOneDetection.pause { WorkflowRunProgress.update_stage!(progress_id, label: "#{stage.label}を実行しています") }
          if stage.parallel
            run_stage_in_parallel(progress_id, stage, actor)
          else
            stage.branches.each { |branch| run_branch(progress_id, stage, branch, actor) }
          end
        end
      end

      WorkflowRunProgress.complete!(progress_id, workflow:)
      Rails.logger.info("Admin::WorkflowRunJob completed workflow=#{workflow.key} progress_id=#{progress_id} actor=#{actor}")
    rescue StandardError => e
      WorkflowRunProgress.fail!(progress_id, message: e.message)
      Rails.logger.error(e.full_message)
      raise
    end

    private

    # 動いている間は、実行の行の更新時刻だけを一定の間隔で進める。手順の途中の進捗は手順の行にしか書かないので、
    # 1 つの手順が進捗の保持時間（2 時間）を超えると、実行中なのに「中断」と出て、2 本目の実行も通ってしまう。
    # 更新時刻のほかの列は書かない（並列のレーンが書く手順の記録を戻さない）。ワーカーが落ちれば止まるので、
    # 本当に止まった実行は、これまでどおり保持時間のあとに「中断」になる
    def with_heartbeat(progress_id)
      stopped = Concurrent::Event.new
      heartbeat = Thread.new do
        until stopped.wait(heartbeat_interval)
          Rails.application.executor.wrap do
            ActiveRecord::Base.connection_pool.with_connection do
              OperationProgress::Record.where(id: progress_id, state: OperationProgress::ACTIVE_STATES)
                                       .update_all(updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
            end
          end
        end
      rescue StandardError => e
        Rails.logger.warn("Admin::WorkflowRunJob heartbeat stopped progress_id=#{progress_id} error=#{e.message}")
      end
      yield
    ensure
      stopped&.set
      heartbeat&.join
    end

    # 片方のレーンが落ちても、もう片方が終わるまで待ってから失敗にする（待たずに終えると、残ったレーンが動いたまま
    # 「失敗」と出て再実行でき、同じレーンが 2 本走る）
    def run_stage_in_parallel(progress_id, stage, actor)
      threads = stage.branches.map do |branch|
        Thread.new do
          Rails.application.executor.wrap do
            ActiveRecord::Base.connection_pool.with_connection do
              run_branch(progress_id, stage, branch, actor)
            end
          end
        rescue StandardError => e
          # スレッドの中では投げない（投げると join がその場で投げ直し、ほかのレーンを待たない）。下で全部待ってから投げる
          Thread.current[:error] ||= e
        end
      end
      threads.each(&:join)
      failed_thread = threads.find { |thread| thread[:error] }
      raise failed_thread[:error] if failed_thread
    end

    # レーンの結果（成否・失敗した手順・配信曲の増減）は、途中で失敗しても実行記録に残す
    def run_branch(progress_id, stage, branch, actor)
      lane = WorkflowLaneSummary.new(branch.key)
      branch.steps.each do |step|
        lane.add_step(**run_step(progress_id, stage, branch, step, actor))
      end
      WorkflowRunProgress.record_lane!(progress_id, branch.key, lane.to_h)
    rescue StandardError => e
      WorkflowRunProgress.record_lane!(progress_id, branch.key, lane.to_h(error: e)) if lane
      Thread.current[:error] = e
      raise
    end

    def run_step(progress_id, stage, branch, step, actor)
      resource = ResourceRegistry.fetch(step.resource_key)
      operation = resource.operations.find { |item| item.key == step.operation_key } ||
                  raise(ArgumentError, "指定されたアクションは見つかりません: #{step.operation_key}")
      step_key = "#{stage.key}:#{branch.key}:#{step.key}"
      max_attempts = operation.repeat_while_created ? operation.max_attempts : 1
      attempt = 0
      child_progress_id = nil
      child_result = {}

      # ワークフローのステップは仕様上1件ずつ逐次実行され、ステップごとに自身の進捗行を
      # 更新する(mark_step!/update_detail!)。これは複数レコードをまとめて扱えない
      # 独立した書き込みであり N+1 の是正対象ではないため、検出を一時停止する。
      NPlusOneDetection.pause do
        loop do
          attempt += 1
          child_progress_id = SecureRandom.uuid
          operation_params = { operation_progress_id: child_progress_id }
          params_summary = OperationLogContext.params_summary(operation_params)
          Rails.logger.info(
            "Admin::WorkflowRunJob step started workflow_progress_id=#{progress_id} step=#{step_key} " \
            "resource=#{resource.key} operation=#{operation.key} attempt=#{attempt} progress_id=#{child_progress_id} " \
            "actor=#{actor} #{params_summary}"
          )
          WorkflowRunProgress.mark_step!(progress_id, step_key, status: 'running', progress_id: child_progress_id, attempt:)
          OperationProgress.enqueue!(child_progress_id, label: "#{operation.label}を開始待ちです")
          result = OperationRunner.new(
            resource:,
            operation:,
            record: nil,
            params: operation_params,
            scope: resource.model.all,
            karaoke_type: WorkflowDefinition::LANE_KARAOKE_TYPES[branch.key]
          ).run
          child_progress = OperationProgress.read(child_progress_id)
          detail = child_progress[:detail]
          # 繰り返し実行では、前の回で失敗した件も次の回で取り直すので、最後の回の失敗だけを数える
          child_result = child_progress[:result].to_h
          WorkflowRunProgress.mark_step!(
            progress_id, step_key,
            status: 'completed', progress_id: child_progress_id, attempt:, detail:,
            failed_count: child_result['failed_count'].to_i, stopped: child_result['stopped'] == true
          )
          Rails.logger.info(
            "Admin::WorkflowRunJob step completed workflow_progress_id=#{progress_id} step=#{step_key} " \
            "resource=#{resource.key} operation=#{operation.key} attempt=#{attempt} progress_id=#{child_progress_id} " \
            "actor=#{actor} #{params_summary}"
          )
          break unless repeat_step?(result, detail, attempt, max_attempts)
        end
      end

      { key: step_key, label: operation.label, failed_count: child_result['failed_count'].to_i, stopped: child_result['stopped'] == true }
    rescue StandardError => e
      WorkflowRunProgress.mark_step!(progress_id, step_key, status: 'failed', progress_id: child_progress_id, error: e.message) if defined?(step_key)
      raise
    end

    def repeat_step?(result, detail, attempt, max_attempts)
      attempt < max_attempts && created_count(result, detail).positive?
    end

    def created_count(result, detail)
      metadata_count = result_metadata_created_count(result)
      return metadata_count if metadata_count

      detail.to_s.scan(/追加(\d+)件/).sum { |match| match.first.to_i }
    end

    def result_metadata_created_count(result)
      return unless result.respond_to?(:metadata)

      result.metadata.dig(:change_summary, :created_count)
    end
  end
end
