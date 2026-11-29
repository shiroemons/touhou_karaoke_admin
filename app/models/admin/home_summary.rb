# frozen_string_literal: true

module Admin
  # ホームに出すものを、ビューがそのまま回せる形で返す。件数は Admin::Metrics（一覧のフィルター）で数え、
  # 押した先の一覧と一致させる
  class HomeSummary
    KIND_ORDER = Badges::KINDS.keys.freeze
    # 種別ごとの行の行き先（配信曲の一覧の「種別」の絞り込みの値）
    KIND_FILTERS = { 'DAM' => 'dam', 'JOYSOUND' => 'joysound', 'JOYSOUND(うたスキ)' => 'joysound_music_post' }.freeze
    # percent は小数 1 桁の割合。path は、その種別で絞った配信曲の一覧
    Segment = Data.define(:karaoke_type, :count, :percent, :path)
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
        rows.original_missing,
        rows.metric(:circle_missing),
        rows.metric(:orphan_artists, note: '掃除候補'),
        rows.metric(:empty_circles, note: '掃除候補')
      ].compact
    end

    # 配信曲になっていない取得データ（次の更新で片付くことが多いもの）。0 件は出さない
    def unregistered
      @unregistered ||= [rows.metric(:unregistered_music_posts), rows.metric(:unregistered_dam_songs)].compact
    end

    def full_update
      run = update_status.full_run
      return unless run

      state, label = update_status.display_state(run)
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

    # 種別ごとの曲数と割合。0 曲の種別は出さない
    def song_segments
      @song_segments ||= begin
        counts = KIND_ORDER.index_with { |type| song_counts[type].to_i }.select { |_, count| count.positive? }
        tenths = percent_tenths(counts)
        counts.map do |type, count|
          Segment.new(karaoke_type: type, count:, percent: tenths.fetch(type) / 10.0,
                      path: helpers.admin_songs_path(filters: { karaoke_type: KIND_FILTERS.fetch(type) }))
        end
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

    def rows
      @rows ||= CountRows.new(counter:, helpers:)
    end

    def song_counts
      @song_counts ||= Song.group(:karaoke_type).count
    end

    # 割合を 0.1% 単位の整数で返す。ふつうに丸めると合計が 99.9 や 100.1 になるので、切り捨てた残りの 0.1 を
    # 端数の大きい種別から順に配り、合計をちょうど 1000（100.0%）にする
    def percent_tenths(counts)
      total = counts.values.sum
      exact = counts.transform_values { |count| count * 1000r / total }
      tenths = exact.transform_values(&:floor)
      rounded_up = exact.max_by(1000 - tenths.values.sum) { |_, value| value - value.floor }.map(&:first)
      rounded_up.each { |type| tenths[type] += 1 }
      tenths
    end
  end
end
