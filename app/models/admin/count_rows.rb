# frozen_string_literal: true

module Admin
  # 件数の 1 行（ホームの「手でやること」と、更新画面の「更新のあとにやること」・配信期限で共用）。
  # 件数は Admin::Metrics（一覧のフィルター）で数え、押した先の一覧と一致させる。0 件の行は作らない
  class CountRows
    # mobile_path は、行き先が PC 専用の画面のときのスマホでの行き先（同じ件数の一覧。なければ path のまま）
    Row = Data.define(:metric, :count, :note, :path, :mobile_path)

    def initialize(counter:, helpers:)
      @counter = counter
      @helpers = helpers
    end

    # 原曲の紐付け待ち。行き先は原曲紐付けの画面（PC 専用）で、内訳に種別ごとの件数を添える。
    # スマホでは原曲未紐付けの配信曲一覧へ（詳細の「原曲」で、候補から選んで 1 曲ずつ紐付けられる）
    def original_missing
      count = counter.count(:original_missing)
      return unless count.positive?

      metric = Metrics.fetch(:original_missing)
      counts = metric.count_by(:karaoke_type)
      note = Badges::KINDS.keys.filter_map { |type| "#{Badges.kind(type).label} #{counts[type].to_fs(:delimited)}" if counts[type].to_i.positive? }.join('・')
      Row.new(metric:, count:, note:, path: helpers.admin_karaoke_song_bulk_edit_path,
              mobile_path: helpers.admin_resources_path(metric.resource, metric.path_options))
    end

    # 一覧のフィルターへのリンク
    def metric(key, note: nil)
      count = counter.count(key)
      return unless count.positive?

      metric = Metrics.fetch(key)
      Row.new(metric:, count:, note:, path: helpers.admin_resources_path(metric.resource, metric.path_options), mobile_path: nil)
    end

    private

    attr_reader :counter, :helpers
  end
end
