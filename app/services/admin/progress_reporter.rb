# frozen_string_literal: true

module Admin
  class ProgressReporter
    def initialize(progress:, status:, label:, range: 8..96, unit: "件")
      @progress = progress
      @status = status
      @label = label
      @range = range
      @unit = unit
    end

    def start(total:)
      call(current: 0, total:, detail: total.positive? ? "処理済み: 0/#{total}#{unit}" : "処理対象はありません")
    end

    def advance(current:, total:, force: false)
      return unless force || current == total || (current % 10).zero?

      call(current:, total:, detail: "処理済み: #{current}/#{total}#{unit}")
    end

    # 件単位の失敗の集計（ParallelProcessor::FailureTracker#summary）を実行記録へ渡す。進捗の表示は変えない
    def report_failures(summary)
      return if summary.blank?

      self.class.report(progress:, failure_summary: summary)
    end

    def self.percentage(current, total, range: 8..96)
      return range.end if total.to_i.zero?

      (range.begin + ((range.end - range.begin) * (current.to_f / total))).floor.clamp(range.begin, range.end)
    end

    def self.report(progress:, **attributes)
      return unless progress

      progress.call(**attributes)
    end

    private

    attr_reader :progress, :status, :label, :range, :unit

    def call(current:, total:, detail:)
      self.class.report(
        progress:,
        percentage: self.class.percentage(current, total, range:),
        status:,
        label:,
        detail:,
        current:,
        total:
      )
    end
  end
end
