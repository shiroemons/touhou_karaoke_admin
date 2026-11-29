# frozen_string_literal: true

module Admin
  # 実行記録（admin_operation_progresses）から「前回どうなったか」を読む
  class OperationHistory
    Run = Data.define(:id, :operation_key, :state, :status, :label, :percentage, :result, :created_at, :finished_at) do
      def active? = state.in?(OperationProgress::ACTIVE_STATES)
      def finished? = state.in?(OperationProgress::FINISHED_STATES)
      def succeeded? = state.in?(OperationProgress::SUCCEEDED_STATES)
    end

    Lane = Data.define(
      :key, :state, :finished_at, :created_count, :updated_count, :deleted_count, :failed_count, :failed_steps, :error, :run_id
    ) do
      def succeeded? = state.in?(OperationProgress::SUCCEEDED_STATES)
    end

    # 手順ごとの結果。件単位の失敗があれば一部失敗、連続失敗で打ち切ったら失敗として見せる
    StepResult = Data.define(:status, :detail, :error, :failed_count, :stopped) do
      def state
        return 'failed' if status == 'failed' || stopped
        return 'partial' if status == 'completed' && failed_count.positive?

        status
      end
    end

    LANE_KEYS = WorkflowDefinition::LANE_KARAOKE_TYPES.keys.freeze
    # レーンの結果を探すのに読むフローの実行数。全体更新は月に数回なので、90 日分でもこれで足りる
    RECENT_WORKFLOW_RUNS = 50

    class << self
      # 操作ごとの最新の実行（実行中を含む）。DISTINCT ON で 1 本のクエリにする
      def latest_runs(operation_keys)
        OperationProgress::Record
          .where(operation_key: operation_keys)
          .select('DISTINCT ON (operation_key) *')
          .order(:operation_key, created_at: :desc)
          .to_h { |record| [record.operation_key, run_from(record)] }
      end

      # 操作の最新の終わった実行。いま実行中の全体更新の、ひとつ前の結果を出すのに使う
      def latest_finished_run(operation_key)
        record = OperationProgress::Record.where(operation_key:, state: OperationProgress::FINISHED_STATES).order(created_at: :desc).first
        run_from(record) if record
      end

      # 実行中のフロー（あれば 1 件）。止まったまま残った行を拾わないよう、進捗の保持時間内に更新されたものに限る
      def active_workflow_run
        record = OperationProgress::Record
                 .where(operation_key: workflow_operation_keys, state: OperationProgress::ACTIVE_STATES)
                 .where(updated_at: OperationProgress::CACHE_TTL.ago..)
                 .order(created_at: :desc)
                 .first
        run_from(record) if record
      end

      # レーンごとの直近の結果（last）と直近の成功（last_success）。全体更新とレーン単体の実行の両方から拾う
      def lanes
        records = OperationProgress::Record
                  .where(operation_key: workflow_operation_keys, state: OperationProgress::FINISHED_STATES)
                  .order(created_at: :desc)
                  .limit(RECENT_WORKFLOW_RUNS)
                  .select(:id, :result)

        LANE_KEYS.index_with do |lane_key|
          entries = records.filter_map { |record| lane_from(record, lane_key) }
          { last: entries.first, last_success: entries.find(&:succeeded?) }
        end
      end

      # 実行ごとの手順の結果 { run_id => { "レーン:手順" => StepResult } }。全体更新とレーン単体では手順の鍵の先頭（stage）が
      # 違うので、レーンと手順の鍵だけで引けるようにする
      def step_results(run_ids)
        OperationProgress::Record.where(id: run_ids.compact.uniq).pluck(:id, :detail).to_h do |id, detail|
          steps = parse_detail(detail).fetch('steps', []).reject { |step| step['status'] == 'manual' }
          [id, steps.to_h { |step| ["#{step['branch_key']}:#{step['resource_key']}:#{step['operation_key']}", step_result_from(step)] }]
        end
      end

      private

      def parse_detail(detail)
        detail.present? ? JSON.parse(detail) : {}
      rescue JSON::ParserError
        {}
      end

      def step_result_from(step)
        StepResult.new(
          status: step['status'], detail: step['detail'].presence, error: step['error'].presence,
          failed_count: step['failed_count'].to_i, stopped: step['stopped'] == true
        )
      end

      def workflow_operation_keys
        (['full'] + LANE_KEYS).map { |key| WorkflowRunProgress.operation_key(key) }
      end

      def run_from(record)
        Run.new(
          id: record.id,
          operation_key: record.operation_key,
          state: record.state,
          status: record.status,
          label: record.label,
          percentage: record.percentage.to_i,
          result: record.result.to_h,
          created_at: record.created_at,
          finished_at: record.finished_at
        )
      end

      def lane_from(record, lane_key)
        lane = record.result.to_h.dig('lanes', lane_key)
        return unless lane

        Lane.new(
          key: lane_key,
          state: lane['state'],
          finished_at: lane['finished_at'] && Time.zone.parse(lane['finished_at']),
          created_count: lane['created_count'].to_i,
          updated_count: lane['updated_count'].to_i,
          deleted_count: lane['deleted_count'].to_i,
          failed_count: lane['failed_count'].to_i,
          failed_steps: Array(lane['failed_steps']),
          error: lane['error'],
          run_id: record.id
        )
      end
    end
  end
end
