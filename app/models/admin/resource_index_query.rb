# frozen_string_literal: true

module Admin
  class ResourceIndexQuery
    # 参照のフィルター（type: :reference）の値。UUID や原作・原曲のコードを受け、それ以外は捨てる
    REFERENCE_FORMAT = /\A[\w-]{1,64}\z/

    # 先読み・表示用の列・並べ替えの候補・1 ページの件数は list（一覧の定義）に従う
    def initialize(resource:, params:, scope:, list:)
      @resource = resource
      @params = params
      @scope = scope
      @list = list
    end

    def records
      records_in(page_window)
    end

    # 窓の最後の 1 ページの行（続きの読み込み）
    def tail_records
      records_in(page_window.tail)
    end

    # いまの並べ替え [列, 向き]。一覧の見出しの aria-sort に使う（指定がなければ nil）
    def sort
      column = list_sort_column
      [column.sort, sort_direction] if column
    end

    def search_query
      scalar_param(:q).to_s.strip.presence
    end

    def total_count
      @total_count ||= filtered_count
    end

    # 一覧の総件数。ホームやメニューの件数（Admin::Metrics）も同じ数え方を使い、押した先の一覧と数字を一致させる。
    # 先読み（includes）は件数に関係しないので外す（フィルターが関連の表を参照すると、外さない限り JOIN して数えてしまう）
    def filtered_count
      filtered_scope.except(:includes).count
    end

    # ページ番号の丸めは一括編集 2 画面と同じ（Admin::PageWindow）。出す範囲は URL（page・through）だけで決める
    def page_window
      @page_window ||= PageWindow.new(requested: scalar_param(:page), through: scalar_param(:through), total_count:, per_page:)
    end

    delegate :page, :total_pages, to: :page_window
    delegate :per_page, to: :list

    # 効いている絞り込み。知らない名前や、フィルターの種類に合わない値（選択肢にない値・Hash など）は捨てる。
    # 配列で来た値は、どれも選択肢にあれば先頭の 1 つとして読む。
    # 画面のラベルや戻り先もこれを使うので、URL を書き換えられても 500 にならない
    def active_filters
      @active_filters ||= raw_filters.each_with_object({}) do |(name, value), result|
        filter = resource.filter_by_name(name)
        normalized = filter && normalized_filter_value(filter, sanitized_filter_value(value))
        result[name.to_s] = normalized if normalized.present?
      end
    end

    def filtered_scope
      @filtered_scope ||= begin
        scoped = apply_includes(scope)
        scoped = apply_search(scoped)
        apply_filters(scoped)
      end
    end

    def ordered_scope
      apply_order(filtered_scope)
    end

    private

    attr_reader :resource, :params, :scope, :list

    def records_in(window)
      paged = window.paginate(ordered_scope)
      return paged if list.select.blank?

      paged.select(model.arel_table[Arel.star], *list.select.map { |name, sql| Arel.sql("(#{sql}) AS #{model.connection.quote_column_name(name)}") })
    end

    def model
      resource.model
    end

    def apply_includes(scoped)
      return scoped if list.includes.blank?

      scoped.includes(*list.includes)
    end

    # 検索。語どうしは AND、列どうしは OR（表記ゆれの扱いは SearchTerms）。関連の列は外部キー（belongs_to）か主キーの
    # IN サブクエリにして、JOIN で行が重複したり、件数を数えるのに DISTINCT が要ったりしないようにする
    def apply_search(scoped)
      return scoped if resource.search.blank?

      SearchTerms.patterns(scalar_param(:q)).reduce(scoped) { |memo, patterns| memo.where(search_condition(patterns)) }
    end

    def search_condition(patterns)
      resource.search.flat_map do |entry|
        next [ilike_any(model, entry, patterns)] unless entry.is_a?(Hash)

        entry.map { |association, columns| association_search_condition(association, Array(columns), patterns) }
      end.reduce(:or)
    end

    def association_search_condition(name, columns, patterns)
      reflection = model.reflect_on_association(name) || raise(ArgumentError, "#{model.name} に関連 #{name} はありません")
      klass = reflection.klass
      condition = columns.map { |column| ilike_any(klass, column, patterns) }.reduce(:or)

      if reflection.belongs_to?
        model.arel_table[reflection.foreign_key].in(klass.unscoped.where(condition).select(reflection.association_primary_key).arel)
      else
        primary_key = model.arel_table[model.primary_key]
        primary_key.in(model.unscoped.joins(name).where(condition).select(primary_key).arel)
      end
    end

    def ilike_any(klass, column, patterns)
      column_sql = "#{klass.quoted_table_name}.#{klass.connection.quote_column_name(column)}"
      Arel::Nodes::Grouping.new(Arel.sql(klass.sanitize_sql_array(["#{column_sql} ILIKE ANY (ARRAY[?])", patterns])))
    end

    def apply_filters(scoped)
      active_filters.reduce(scoped) { |filtered_scope, (name, value)| resource.filter_by_name(name).apply.call(filtered_scope, value) }
    end

    def raw_filters
      raw = params[:filters]
      raw = raw.to_unsafe_h if raw.respond_to?(:to_unsafe_h)
      raw.is_a?(Hash) ? raw : {}
    end

    # フィルターの種類ごとの値の形: presence_groups は { 列 => present/missing }、
    # reference は ID やコード 1 つ（形だけ確かめる）、ほかは選択肢 1 つ
    def normalized_filter_value(filter, value)
      return (value if valid_presence_group_filter?(filter, value)) if filter.type == :presence_groups
      return (value if value.is_a?(String) && value.match?(REFERENCE_FORMAT)) if filter.type == :reference
      return if value.is_a?(Hash)

      values = Array(value)
      choices = filter.options.keys.map(&:to_s)
      return unless values.present? && values.all? { |item| choices.include?(item) }

      values.first
    end

    def sanitized_filter_value(value)
      if value.is_a?(Array)
        value.map(&:to_s).filter_map(&:presence)
      elsif value.is_a?(Hash)
        value.each_with_object({}) do |(key, item), result|
          sanitized_item = item.to_s.presence
          result[key.to_s] = sanitized_item if sanitized_item
        end
      else
        value.to_s.presence
      end
    end

    def valid_presence_group_filter?(filter, value)
      return false unless value.is_a?(Hash) && value.present?

      valid_keys = filter.options.keys.map(&:to_s)
      valid_values = %w[present missing]
      value.all? do |key, item|
        valid_keys.include?(key.to_s) && valid_values.include?(item.to_s)
      end
    end

    # 並べ替えは、列の定義にある実際の列だけ。同じ値の行が入れ替わらないよう、主キーで並びを固定する
    def apply_order(scoped)
      column = list_sort_column
      return scoped.order(resource.order).order(model.arel_table[model.primary_key]) unless column

      scoped.reorder(column.sort => sort_direction, model.primary_key => sort_direction)
    end

    def list_sort_column
      list.columns.find { |column| column.sort && column.sort.to_s == scalar_param(:sort).to_s }
    end

    def sort_direction
      params[:direction] == 'asc' ? :asc : :desc
    end

    def scalar_param(key)
      value = params[key]
      return nil if value.is_a?(Array) || value.is_a?(Hash) || value.is_a?(ActionController::Parameters)

      value
    end
  end
end
