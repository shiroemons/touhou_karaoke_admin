# frozen_string_literal: true

module Admin
  # ホームの「次はこれ」。優先順を固定したルール表で、上から最初に当てはまる 1 つだけを返す（賢くしない）。
  # 配信曲に未登録の取得データは条件に使わない。取得に失敗した候補は正常な更新でも残り、ここが詰まるため
  class NextActions
    # quiet は主ボタンにせず控えめに出すもの。pc_only は行き先が PC 専用の画面（スマホではボタンを出さない）
    Action = Data.define(:key, :message, :button, :path, :screen, :quiet, :pc_only) do
      def initialize(button: nil, path: nil, screen: nil, quiet: false, pc_only: false, **)
        super
      end
    end

    RULES = %i[running failed stale original_missing circle_missing cleanup].freeze
    WORKFLOW_BUTTON = '更新画面へ'

    # update_status は UpdateStatus、counter は Metrics::Counter、helpers はパスを組み立てるもの（ビューやコントローラー）
    def initialize(update_status:, counter:, helpers:)
      @update_status = update_status
      @counter = counter
      @helpers = helpers
    end

    def call
      RULES.each do |rule|
        action = send(rule)
        return action if action
      end

      Action.new(key: :none, message: 'やることはありません')
    end

    private

    attr_reader :update_status, :counter, :helpers

    def running
      run = update_status.active_run
      return unless run

      workflow_key = run.operation_key.delete_prefix('workflow:')
      Action.new(
        key: :running,
        message: "#{WorkflowDefinition.fetch(workflow_key).label}を実行中です（#{run.percentage}%）",
        button: '進捗を見る',
        path: helpers.admin_workflow_steps_path(workflow_key, run_id: run.id),
        screen: :workflow
      )
    end

    def failed
      lane_keys = update_status.failed_lane_keys
      return if lane_keys.empty?

      Action.new(key: :failed, message: "#{lane_labels(lane_keys)}の前回の更新が失敗しました", button: WORKFLOW_BUTTON,
                 path: helpers.admin_workflow_path, screen: :workflow)
    end

    def stale
      lane_keys = update_status.stale_lane_keys
      return if lane_keys.empty?

      Action.new(key: :stale, message: stale_message(lane_keys), button: WORKFLOW_BUTTON, path: helpers.admin_workflow_path, screen: :workflow)
    end

    def original_missing
      count = counter.count(:original_missing)
      return unless count.positive?

      Action.new(
        key: :original_missing,
        message: "原曲の紐付け待ちが #{count.to_fs(:delimited)} 曲あります",
        button: '原曲紐付けへ',
        path: helpers.admin_karaoke_song_bulk_edit_path,
        screen: :original_link,
        pc_only: true
      )
    end

    def circle_missing
      metric = Metrics.fetch(:circle_missing)
      count = counter.count(metric.key)
      return unless count.positive?

      Action.new(
        key: :circle_missing,
        message: "サークル未設定のアーティストが #{count.to_fs(:delimited)} 人います",
        button: 'アーティストへ',
        screen: :display_artists,
        path: helpers.admin_resources_path(metric.resource, metric.path_options)
      )
    end

    def cleanup
      orphans = counter.count(:orphan_artists)
      empty_circles = counter.count(:empty_circles)
      return unless (orphans + empty_circles).positive?

      metric = Metrics.fetch(orphans.positive? ? :orphan_artists : :empty_circles)
      Action.new(
        key: :cleanup,
        message: "掃除候補があります（孤立アーティスト #{orphans.to_fs(:delimited)}・空のサークル #{empty_circles.to_fs(:delimited)}）",
        button: "#{metric.label}を見る",
        screen: orphans.positive? ? :display_artists : :circles,
        path: helpers.admin_resources_path(metric.resource, metric.path_options),
        quiet: true
      )
    end

    # 3 レーンとも古いなら全体更新を勧める。一部だけなら、日数のあるレーンと記録のないレーンを分けて言う
    def stale_message(lane_keys)
      successes = update_status.lanes.slice(*lane_keys).transform_values { |lane| lane[:last_success]&.finished_at }
      recorded, unrecorded = lane_keys.partition { |key| successes[key] }
      days = update_status.days_ago(successes.values.compact.min)

      if lane_keys.size == OperationHistory::LANE_KEYS.size
        detail = recorded.empty? ? 'まだ記録がありません' : ["前回の更新から #{days} 日", ("#{lane_labels(unrecorded)}は記録なし" if unrecorded.any?)].compact.join('、')
        return "全体更新を実行しましょう（#{detail}）"
      end

      [
        ("#{lane_labels(recorded)}の前回の更新から #{days} 日たっています" if recorded.any?),
        ("#{lane_labels(unrecorded)}は更新の記録がありません" if unrecorded.any?)
      ].compact.join('。')
    end

    def lane_labels(lane_keys)
      lane_keys.map { |key| WorkflowDefinition.lane_label(key) }.join('・')
    end
  end
end
