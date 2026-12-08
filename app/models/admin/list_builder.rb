# frozen_string_literal: true

module Admin
  # 一覧の定義を書く DSL。List・Column・Chip・Segment の意味は resource_registry.rb を参照。
  # 定義の打ち間違い（ないフィルター・列・パーシャル）は test/models/admin/resource_registry_test.rb の整合テストで止める
  module ListBuilder
    LIST_PER_PAGE = 50
    COLUMN_PRIORITIES = %i[primary secondary wide].freeze
    COLUMN_WIDTHS = [nil, :main, :narrow, :title, :text, :group, :code, :date, :icons].freeze
    COLUMN_FORMATS = %i[text date number].freeze

    private

    def list(columns:, **options)
      primary = columns.count { |column| column.priority == :primary }
      raise ArgumentError, "primary columns must be 1 or 2 (#{primary})" unless primary.between?(1, 2)

      List.new(
        columns:,
        segment: options.fetch(:segment, nil),
        chips: options.fetch(:chips, []),
        more: options.fetch(:more, {}),
        select: options.fetch(:select, {}),
        includes: options.fetch(:includes, []),
        header_links: options.fetch(:header_links, []),
        empty_links: options.fetch(:empty_links, []),
        per_page: options.fetch(:per_page, LIST_PER_PAGE),
        search_placeholder: options.fetch(:search_placeholder, nil),
        searchable: options.fetch(:searchable, true),
        tabs: options.fetch(:tabs, []),
        summary: options.fetch(:summary, nil)
      )
    end

    def column(key, label:, **options)
      priority = options.fetch(:priority, :secondary)
      raise ArgumentError, "unknown priority #{priority}" unless priority.in?(COLUMN_PRIORITIES)

      width = options.fetch(:width, nil)
      raise ArgumentError, "unknown width #{width}" unless width.in?(COLUMN_WIDTHS)

      format = options.fetch(:format, :text)
      raise ArgumentError, "unknown format #{format}" unless format.in?(COLUMN_FORMATS)

      Column.new(key:, label:, priority:, sort: options.fetch(:sort, nil), cell: options.fetch(:cell, nil),
                 format:, align: options.fetch(:align, :start), width:)
    end

    # 排他の選択。labels は選択肢の値ごとの短い名前（なければフィルターの選択肢の名前）
    def segment(filter, label:, all_label: 'すべて', labels: {})
      Segment.new(filter:, label:, all_label:, labels: labels.transform_keys(&:to_s))
    end

    # 件数付きのチップは chip(metric: :original_missing, label: ...) と書き、絞り込みを Admin::Metrics の定義から引く。
    # 件数のないチップは chip(:created_since, :last_7_days, label: ...)
    def chip(filter = nil, value = nil, label:, metric: nil)
      if metric
        raise ArgumentError, "chip #{label}: give either a metric or a filter, not both" if filter || value

        metric_filters = Metrics.fetch(metric).filters
        raise ArgumentError, "chip #{label}: metric #{metric} must narrow by exactly one filter" unless metric_filters.size == 1

        filter, value = metric_filters.first
      end
      Chip.new(filter:, value: value.to_s, label:, metric:)
    end
  end
end
