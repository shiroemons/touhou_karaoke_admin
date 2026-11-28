# frozen_string_literal: true

module Admin
  class ResourceIndexQuery
    # 参照のフィルター（type: :reference）の値。UUID や原作・原曲のコードを受け、それ以外は捨てる
    REFERENCE_FORMAT = /\A[\w-]{1,64}\z/

    # list を渡すと新しい一覧として読む（先読み・表示用の列・並べ替えの候補・1 ページの件数を list の定義に従う）
    def initialize(resource:, params:, scope:, per_page_options: nil, list: nil)
      @resource = resource
      @params = params
      @scope = scope
      @list = list
      @per_page_options = list ? [list.per_page] : per_page_options
    end

    def records
      paged = ordered_scope.offset((page - 1) * per_page).limit(per_page)
      return paged if list.nil? || list.select.blank?

      paged.select(model.arel_table[Arel.star], *list.select.map { |name, sql| Arel.sql("(#{sql}) AS #{model.connection.quote_column_name(name)}") })
    end

    # いまの並べ替え [列, 向き]。新しい一覧の見出しの aria-sort に使う（指定がなければ nil）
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

    def total_pages
      [(total_count.to_f / per_page).ceil, 1].max
    end

    # 新しい一覧は最後のページで止める（大きすぎる数で OFFSET があふれて 500 にならないように）
    def page
      requested_page = scalar_param(:page).to_i
      requested_page = 1 unless requested_page.positive?
      list ? [requested_page, total_pages].min : requested_page
    end

    def per_page
      requested_per_page = scalar_param(:per_page).to_i
      @per_page_options.include?(requested_per_page) ? requested_per_page : @per_page_options.first
    end

    def view_mode
      params[:view_mode] == 'paginated' ? 'paginated' : 'infinite'
    end

    # 効いている絞り込み。知らない名前や、フィルターの種類に合わない値（1 つの値のところに配列など）は捨てる。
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

    def model
      resource.model
    end

    def apply_includes(scoped)
      includes = list ? list.includes : resource.includes
      return scoped if includes.blank?

      scoped.includes(*includes)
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

    # フィルターの種類ごとの値の形: presence_groups は { 列 => present/missing }、checkboxes は選択肢の配列、
    # reference は ID やコード 1 つ（形だけ確かめる）、ほかは選択肢 1 つ
    def normalized_filter_value(filter, value)
      return (value if valid_presence_group_filter?(filter, value)) if filter.type == :presence_groups
      return (value if value.is_a?(String) && value.match?(REFERENCE_FORMAT)) if filter.type == :reference
      return if value.is_a?(Hash)

      values = Array(value)
      choices = filter.options.keys.map(&:to_s)
      return unless values.present? && values.all? { |item| choices.include?(item) }

      filter.type == :checkboxes ? values : values.first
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

    def apply_order(scoped)
      return apply_list_order(scoped) if list

      sort_field = resource.fields.find { |field| field.sortable && field.name.to_s == scalar_param(:sort).to_s }
      direction = sort_direction
      sort_column = (sort_field&.sort_by || sort_field&.name).to_s

      if sort_field && model.column_names.include?(sort_column)
        scoped.reorder(sort_column => direction)
      elsif sort_field&.count_association
        apply_count_order(scoped, sort_field, direction)
      elsif sort_field&.type == :belongs_to
        apply_association_order(scoped, sort_field, direction)
      elsif resource.order.present?
        scoped.order(resource.order)
      else
        scoped
      end
    end

    # 新しい一覧の並べ替えは、列の定義にある実際の列だけ。同じ値の行が入れ替わらないよう、主キーで並びを固定する
    def apply_list_order(scoped)
      column = list_sort_column
      return scoped.order(resource.order).order(model.arel_table[model.primary_key]) unless column

      scoped.reorder(column.sort => sort_direction, model.primary_key => sort_direction)
    end

    def list_sort_column
      return unless list

      list.columns.find { |column| column.sort && column.sort.to_s == scalar_param(:sort).to_s }
    end

    def sort_direction
      params[:direction] == 'asc' ? :asc : :desc
    end

    def apply_association_order(scoped, field, direction)
      association = model.reflect_on_association(field.name)
      return scoped unless association

      sort_column = association_sort_column(association.klass)
      return scoped unless sort_column

      scoped.left_outer_joins(field.name).reorder(association.klass.arel_table[sort_column].public_send(direction))
    end

    def apply_count_order(scoped, field, direction)
      association = model.reflect_on_association(field.count_association)
      return scoped unless association

      quoted_table = association.klass.quoted_table_name
      quoted_primary_key = association.klass.connection.quote_column_name(association.klass.primary_key)
      count_expression = "COUNT(DISTINCT #{quoted_table}.#{quoted_primary_key}) #{direction.to_s.upcase}"

      scoped
        .left_outer_joins(field.count_association)
        .group("#{model.quoted_table_name}.#{model.connection.quote_column_name(model.primary_key)}")
        .reorder(Arel.sql(count_expression))
    end

    def association_sort_column(klass)
      associated_resource = ResourceRegistry.all.values.find { |item| item.model == klass }
      resource_title = associated_resource&.title
      candidates = [resource_title.respond_to?(:call) ? nil : resource_title, :name, :title, :display_title, :url, :code, :id].compact.map(&:to_s)
      candidates.find { |column| klass.column_names.include?(column) }
    end

    def scalar_param(key)
      value = params[key]
      return nil if value.is_a?(Array) || value.is_a?(Hash) || value.is_a?(ActionController::Parameters)

      value
    end
  end
end
