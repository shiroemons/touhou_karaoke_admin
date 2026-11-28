# frozen_string_literal: true

module Admin
  # 件数の 1 行（ホームの「手でやること」と、更新画面の「更新のあとにやること」・配信期限で共用）。
  # 件数は Admin::Metrics（一覧のフィルター）で数え、押した先の一覧と一致させる。0 件の行は作らない
  class CountRows
    # pc_only は行き先が PC 専用の画面（スマホでは押せない行にする）
    Row = Data.define(:metric, :count, :note, :path, :screen, :pc_only)

    def initialize(counter:, helpers:)
      @counter = counter
      @helpers = helpers
    end

    # 原曲の紐付け待ち。行き先は原曲紐付けの画面（PC 専用）で、内訳に種別ごとの件数を添える
    def original_missing
      count = counter.count(:original_missing)
      return unless count.positive?

      metric = Metrics.fetch(:original_missing)
      counts = metric.count_by(:karaoke_type)
      note = Badges::KINDS.keys.filter_map { |type| "#{Badges.kind(type).label} #{counts[type].to_fs(:delimited)}" if counts[type].to_i.positive? }.join('・')
      Row.new(metric:, count:, note:, path: helpers.admin_karaoke_song_bulk_edit_path, screen: :original_link, pc_only: true)
    end

    # 一覧のフィルターへのリンク。screen は行き先のメニュー項目（Turbo で移るかを決める）
    def metric(key, screen, note: nil)
      count = counter.count(key)
      return unless count.positive?

      metric = Metrics.fetch(key)
      Row.new(metric:, count:, note:, path: helpers.admin_resources_path(metric.resource, metric.path_options), screen:, pc_only: false)
    end

    private

    attr_reader :counter, :helpers
  end
end
