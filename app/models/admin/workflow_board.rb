# frozen_string_literal: true

module Admin
  # 更新画面に出すもの。前回の結果は実行記録（UpdateStatus・OperationHistory）から、件数は Admin::Metrics から読む
  class WorkflowBoard
    # 全体更新の前回。所要は分、件数はレーンの合計
    FullUpdate = Data.define(:state, :label, :finished_at, :days, :stale, :minutes, :created_count, :updated_count, :deleted_count)
    Lane = Data.define(:key, :label, :karaoke_type, :last, :days, :stale, :steps, :failure_notes, :deadlines)
    # 手順。result は前回その手順まで進んだときの結果（なければ nil）
    Step = Data.define(:key, :number, :label, :note, :result, :operation_path) do
      def retry? = result&.state.in?(%w[failed partial])
    end

    attr_reader :update_status

    delegate :running?, to: :update_status

    def initialize(update_status:, counter:, helpers:)
      @update_status = update_status
      @counter = counter
      @helpers = helpers
    end

    def progress
      run = update_status.active_run
      @progress ||= RunProgress.new(run.id, WorkflowRunProgress.read(run.id)) if run
    end

    # 全体更新の前回。いま実行中の全体更新は上の進捗に出すので、ここにはそのひとつ前の終わった実行を出す
    def full_update
      run = update_status.full_run
      run = OperationHistory.latest_finished_run(run.operation_key) if run && run.id == update_status.active_run&.id
      return unless run

      state, label = update_status.display_state(run)
      lanes = run.result.fetch('lanes', {}).values
      FullUpdate.new(
        state:, label:, finished_at: run.finished_at, days: update_status.days_ago(run.finished_at),
        stale: run.finished_at.present? && update_status.stale_since?(run.finished_at),
        minutes: (((run.finished_at - run.created_at) / 60).ceil if run.finished_at),
        **%w[created_count updated_count deleted_count].to_h { |key| [key.to_sym, lanes.sum { |lane| lane[key].to_i }] }
      )
    end

    # 全体更新で処理する順（うたスキ → JOYSOUND・DAM）
    def lanes
      @lanes ||= OperationHistory::LANE_KEYS.map { |key| lane(key) }
    end

    # 更新のあとにやること。直近のレーンの結果が成功（一部失敗を含む）で、実行中でないときだけ出す
    def after_update
      return if running?

      latest = update_status.lanes.values.filter_map { |lane| lane[:last] }.max_by(&:finished_at)
      return unless latest&.succeeded?

      [rows.original_missing, rows.metric(:circle_missing, :display_artists)].compact
    end

    private

    attr_reader :counter, :helpers

    def rows
      @rows ||= CountRows.new(counter:, helpers:)
    end

    def lane(key)
      branch = WorkflowDefinition.lane(key)
      last = update_status.lanes.dig(key, :last)
      steps = lane_steps(branch, last)

      Lane.new(
        key:, label: branch.label, karaoke_type: WorkflowDefinition::LANE_KARAOKE_TYPES.fetch(key), last:,
        days: (update_status.days_ago(last.finished_at) if last&.finished_at), stale: update_status.stale_lane_keys.include?(key),
        steps:, failure_notes: failure_notes(last, steps), deadlines: deadlines(key)
      )
    end

    def lane_steps(branch, last)
      results = step_results[last&.run_id] || {}
      branch.steps.each_with_index.map do |step, index|
        resource = ResourceRegistry.fetch(step.resource_key)
        operation = resource.operations.find { |item| item.key == step.operation_key }
        Step.new(key: step.key, number: index + 1, label: operation.label, note: step.note, result: results["#{branch.key}:#{step.key}"],
                 operation_path: helpers.admin_resource_collection_operation_path(resource, operation.key))
      end
    end

    # 「手順4で3件失敗」「手順1で打ち切り」。記録の手順の鍵は「stage:レーン:手順」なので、末尾で突き合わせる
    def failure_notes(last, steps)
      return [] unless last

      last.failed_steps.filter_map do |failed|
        step = steps.find { |item| failed['key'].to_s.end_with?(":#{item.key}") }
        next unless step

        failed['stopped'] ? "手順#{step.number}で打ち切り" : "手順#{step.number}で#{failed['failed_count']}件失敗"
      end
    end

    # 前回の実行（全体更新とレーン単体）の手順の結果を 1 本で読む
    def step_results
      @step_results ||= OperationHistory.step_results(update_status.lanes.values.filter_map { |lane| lane[:last]&.run_id })
    end

    def deadlines(key)
      return [] unless key == 'music_post'

      [rows.metric(:expired_music_posts, :joysound_music_posts), rows.metric(:music_posts_within_30_days, :joysound_music_posts)].compact
    end
  end
end
