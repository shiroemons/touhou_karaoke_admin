# frozen_string_literal: true

module Admin
  # 新しい一覧（admin_next）の定義を書く DSL。List・Column・Chip の意味は resource_registry.rb を参照
  module ListBuilder
    LIST_PER_PAGE = 50
    COLUMN_PRIORITIES = %i[primary secondary wide].freeze
    COLUMN_WIDTHS = [nil, :main, :code, :date, :icons].freeze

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
        search_placeholder: options.fetch(:search_placeholder, nil)
      )
    end

    def column(key, label:, **options)
      priority = options.fetch(:priority, :secondary)
      raise ArgumentError, "unknown priority #{priority}" unless priority.in?(COLUMN_PRIORITIES)

      width = options.fetch(:width, nil)
      raise ArgumentError, "unknown width #{width}" unless width.in?(COLUMN_WIDTHS)

      Column.new(key:, label:, priority:, sort: options.fetch(:sort, nil), cell: options.fetch(:cell, nil),
                 format: options.fetch(:format, :text), align: options.fetch(:align, :start), width:)
    end

    def chip(filter, value, label:, metric: nil)
      Chip.new(filter:, value: value.to_s, label:, metric:)
    end
  end
end
