# frozen_string_literal: true

module Admin
  # ホームに出すものを、ビューがそのまま回せる形で返す。件数は Admin::Metrics（一覧のフィルター）で数え、
  # 押した先の一覧と一致させる
  class HomeSummary
    KIND_ORDER = Badges::KINDS.keys.freeze
    Segment = Data.define(:karaoke_type, :count, :ratio)
    # 件数の 1 行。pc_only は行き先が PC 専用の画面（スマホでは押せない行にする）
    Row = Data.define(:metric, :count, :note, :path, :screen, :pc_only)
    # 更新カードの「全体更新」の行。stale は最後の実行から 14 日以上たったか
    FullUpdate = Data.define(:state, :label, :finished_at, :days, :stale)
    LaneResult = Data.define(:key, :karaoke_type, :lane)

    attr_reader :update_status

    def initialize(update_status:, counter:, helpers:)
      @update_status = update_status
      @counter = counter
      @helpers = helpers
    end

    # 手でやること。0 件の行は出さない
    def tasks
      @tasks ||= [
        original_missing_row,
        metric_row(:circle_missing, :display_artists),
        metric_row(:orphan_artists, :display_artists, note: '掃除候補'),
        metric_row(:empty_circles, :circles, note: '掃除候補')
      ].compact
    end

    # 配信曲になっていない取得データ（次の更新で片付くことが多いもの）。0 件は出さない
    def unregistered
      @unregistered ||= [metric_row(:unregistered_music_posts, :joysound_music_posts), metric_row(:unregistered_dam_songs, :dam_songs)].compact
    end

    def full_update
      run = update_status.full_run
      return unless run

      # 実行中のまま残った行は、止まったものとして見せる（メニューや「次はこれ」と食い違わないように）
      state, label = update_status.abandoned?(run) ? %w[failed 中断] : [run.state, nil]
      FullUpdate.new(state:, label:, finished_at: run.finished_at, days: update_status.days_ago(run.finished_at),
                     stale: run.finished_at.present? && update_status.stale_since?(run.finished_at))
    end

    # レーンごとの前回の結果。どのレーンにも記録がなければ空（カードは 1 行の案内だけにする）
    def lanes
      results = OperationHistory::LANE_KEYS.map do |key|
        LaneResult.new(key:, karaoke_type: WorkflowDefinition::LANE_KARAOKE_TYPES.fetch(key), lane: update_status.lanes.dig(key, :last))
      end
      results.any?(&:lane) ? results : []
    end

    def songs_total
      song_counts.values.sum
    end

    # 種別の積み上げ棒。割合は表示用に丸める（合計が 100 にならないことがある）
    def song_segments
      total = songs_total
      KIND_ORDER.filter_map do |type|
        count = song_counts[type].to_i
        Segment.new(karaoke_type: type, count:, ratio: total.zero? ? 0 : (count * 100.0 / total)) if count.positive?
      end
    end

    # 原曲紐付け率（%）。配信曲がないときは nil
    def link_rate
      total = songs_total
      return if total.zero?

      ((total - counter.count(:original_missing)) * 100.0 / total).floor(1)
    end

    def original_missing_count
      counter.count(:original_missing)
    end

    private

    attr_reader :counter, :helpers

    def original_missing_row
      count = counter.count(:original_missing)
      return unless count.positive?

      counts = Metrics.fetch(:original_missing).count_by(:karaoke_type)
      note = KIND_ORDER.filter_map { |type| "#{Badges.kind(type).label} #{counts[type].to_fs(:delimited)}" if counts[type].to_i.positive? }.join('・')
      Row.new(metric: Metrics.fetch(:original_missing), count:, note:, path: helpers.admin_karaoke_song_bulk_edit_path,
              screen: :original_link, pc_only: true)
    end

    def metric_row(key, screen, note: nil)
      metric = Metrics.fetch(key)
      count = counter.count(key)
      return unless count.positive?

      Row.new(metric:, count:, note:, path: helpers.admin_resources_path(metric.resource, metric.path_options), screen:, pc_only: false)
    end

    def song_counts
      @song_counts ||= Song.group(:karaoke_type).count
    end
  end
end
