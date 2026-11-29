# frozen_string_literal: true

module Admin
  # 更新（全体更新と 3 レーン）の今の状態。メニューの印・ホームの「次はこれ」と更新カードで共用する。
  # 値は使うときに読んで覚えておく（メニューは full_run を使わないので、全画面が 3 本読まずに済む）
  class UpdateStatus
    # 全体更新は月に数回なので、最後の成功から 14 日以上たったら「更新が必要」とみなす
    STALE_AFTER = 14.days

    def self.current
      new
    end

    # active_run・full_run・lanes を渡すと、その値を使う（テスト用）。lanes は OperationHistory.lanes の形
    def initialize(now: Time.current, **values)
      @now = now
      @values = values.slice(:active_run, :full_run, :lanes)
    end

    def active_run
      value(:active_run) { OperationHistory.active_workflow_run }
    end

    def full_run
      value(:full_run) { OperationHistory.latest_runs([WorkflowRunProgress.operation_key('full')]).values.first }
    end

    def lanes
      value(:lanes) { OperationHistory.lanes }
    end

    def running?
      active_run.present?
    end

    # 実行中のまま残った行（ワーカーが落ちたなど）。進捗の保持時間を過ぎると active_run には出てこない
    def abandoned?(run)
      run.active? && active_run&.id != run.id
    end

    # 実行の見せ方 [状態, 表示名]。実行中のまま残った行は、止まったもの（✕ 中断）として見せる
    def display_state(run)
      abandoned?(run) ? %w[failed 中断] : [run.state, nil]
    end

    # 直近の実行が失敗（打ち切りを含む）したレーン。一部失敗は日常的に起きるので含めない
    def failed_lane_keys
      lanes.select { |_key, lane| lane[:last]&.state == 'failed' }.keys
    end

    # 最後の成功から 14 日以上たったか、成功の記録がないレーン
    def stale_lane_keys
      lanes.select { |_key, lane| stale_since?(lane[:last_success]&.finished_at) }.keys
    end

    def stale_since?(time)
      time.nil? || time <= now - STALE_AFTER
    end

    # メニューの「更新」に付ける印。実行中 > 失敗 > 更新が必要 の順で 1 つだけ
    def mark
      return :running if running?
      return :failed if failed_lane_keys.any?

      :stale if stale_lane_keys.any?
    end

    def days_ago(time)
      ((now - time) / 1.day).floor if time
    end

    private

    attr_reader :now

    def value(key)
      return @values[key] if @values.key?(key)

      @values[key] = yield
    end
  end
end
