# frozen_string_literal: true

module Admin
  # 実行中のフローの進捗（WorkflowRunProgress.read の値）を、進捗の部分 HTML がそのまま回せる形にする
  class RunProgress
    # レーンごとの進み具合。number は今の手順（完了したレーンは nil）
    LaneProgress = Data.define(:key, :label, :karaoke_type, :state, :done, :total, :number, :step_label)

    attr_reader :id

    def self.unknown(id)
      new(id, OperationProgress.unknown_payload)
    end

    def initialize(id, payload)
      @id = id
      @payload = payload
    end

    def workflow_key
      payload.dig(:workflow, :workflow_key)
    end

    def state
      payload[:state].to_s
    end

    def active?
      state.in?(OperationProgress::ACTIVE_STATES)
    end

    # 「全体更新を実行しています」「DAMを開始待ちです」「全体更新が完了しました」など、今の状態の 1 文
    def label
      payload[:label]
    end

    # 単発の操作の結果の文（「DB変更: 追加1件」など）。フローの進捗は同じ列に手順の記録（JSON）を持つので、
    # 文としては出さない（手順の進み具合はレーンで出す）
    def detail
      payload[:detail] unless payload.key?(:workflow)
    end

    def percentage
      payload[:percentage].to_i
    end

    def lanes
      @lanes ||= steps.group_by { |step| step[:branch_key] }.map { |key, lane_steps| lane_progress(key, lane_steps) }
    end

    # 読み上げる 1 文。手順が進んだときだけ変わるように、% は入れない
    def announcement
      return label unless active? && lanes.any?

      parts = lanes.map { |lane| lane.number ? "#{lane.label}は手順#{lane.number}/#{lane.total}" : "#{lane.label}は完了" }
      "#{label}。#{parts.join('、')}"
    end

    private

    attr_reader :payload

    def steps
      Array(payload.dig(:workflow, :steps)).reject { |step| step[:status] == 'manual' }
    end

    def lane_progress(key, lane_steps)
      statuses = lane_steps.pluck(:status)
      done = statuses.count('completed')
      state = if statuses.include?('failed') then 'failed'
              elsif done == lane_steps.size then 'completed'
              elsif statuses.include?('running') then 'running'
              else 'pending'
              end
      current = lane_steps.find { |step| step[:status].in?(%w[running failed]) } || lane_steps.find { |step| step[:status] == 'pending' }
      number = lane_steps.index(current) + 1 if current && state != 'completed'

      LaneProgress.new(key:, label: lane_steps.first[:branch_label], karaoke_type: WorkflowDefinition::LANE_KARAOKE_TYPES[key], state:,
                       done:, total: lane_steps.size, number:, step_label: (current[:label] if number))
    end
  end
end
