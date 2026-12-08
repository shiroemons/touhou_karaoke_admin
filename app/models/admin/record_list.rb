# frozen_string_literal: true

module Admin
  # 一覧の画面に出すものを組み立てる。条件を変えるボタンの行き先（GET の引数）はサーバーで作り、
  # 押したときの状態がずれないようにする（チップ・並べ替え・ページはどれも、いまの条件から 1 か所だけ変えた引数を持つ）
  class RecordList
    Option = Data.define(:label, :active, :params)
    ChipState = Data.define(:label, :count, :active, :params)
    ActiveCondition = Data.define(:label, :params)

    attr_reader :resource, :query

    delegate :list, to: :resource
    delegate :page_window, to: :query
    delegate :sort, to: :query, prefix: :current
    delegate :columns, to: :list
    delegate :page, :last_page, :total_pages, :first_position, :last_position, to: :page_window

    def initialize(resource:, query:, scope:, counter:)
      @resource = resource
      @query = query
      @scope = scope
      @counter = counter
    end

    def records
      @records ||= query.records.to_a
    end

    def tail_records
      @tail_records ||= query.tail_records.to_a
    end

    def filtered_count
      query.total_count
    end

    # 絞り込んでいるときだけ全体の件数を数える（「全 3,841 件中 22 件」）
    def total_count
      @total_count ||= filtering? ? scope.count : filtered_count
    end

    def filtering?
      q.present? || filters.present?
    end

    def q
      query.search_query
    end

    def filters
      @filters ||= query.active_filters
    end

    # いまの条件（検索語・絞り込み・並べ替え）。ページは含めない
    def state
      { q:, filters: filters.presence, sort: current_sort&.first, direction: current_sort&.last }.compact
    end

    # いまの条件の 1 か所を変えた引数。ページは 1 に戻す
    def params_with(filters: nil, **changes)
      next_state = state.merge(changes)
      next_state[:filters] = self.filters.merge(filters).compact.presence if filters
      next_state.compact
    end

    # セグメントの選択肢（先頭が「すべて」）。セグメントのない一覧は空
    def segment
      return [] unless (definition = list.segment)

      name = definition.filter.to_s
      current = filters[name]
      all = Option.new(label: definition.all_label, active: current.nil?, params: params_with(filters: { name => nil }))
      [all] + resource.filter_by_name(name).options.map do |value, label|
        Option.new(label: definition.labels.fetch(value.to_s, label), active: current == value.to_s, params: params_with(filters: { name => value.to_s }))
      end
    end

    # 件数付きのチップは、未適用で 0 件なら出さない。適用中なら 0 件でも出す（片付けた瞬間にレイアウトが跳ねないように）
    def chips
      list.chips.filter_map do |chip|
        active = filters[chip.filter.to_s] == chip.value
        count = (counter.count(chip.metric) if chip.metric)
        next if count&.zero? && !active

        ChipState.new(label: chip.label, count:, active:, params: params_with(filters: { chip.filter.to_s => (active ? nil : chip.value) }))
      end
    end

    # 「＋条件」の選択肢。選ぶと、その条件だけを入れ替える
    def more_options
      list.more.flat_map do |name, values|
        filter = resource.filter_by_name(name)
        values.map do |value|
          Option.new(label: condition_text(filter, option_label(filter, value)), active: filters[name.to_s] == value,
                     params: params_with(filters: { name.to_s => (filters[name.to_s] == value ? nil : value) }))
        end
      end
    end

    # 外せる条件のチップ（検索語と、セグメント・チップでは見えない条件）。セグメントと、押されたチップは押下状態で見えるので二重に出さない。
    # 「＋条件」で選んだものに加え、URL で付いた条件（サービスの有無など）もここに出して、外せるようにする。
    # チップと同じ条件の別の値（チップは「家庭用対応」、＋条件で「スマートフォン」）は、どのチップも押されないのでここに出す
    def active_conditions
      conditions = filters.reject { |name, value| shown_as_button?(name, value) }.map do |name, value|
        ActiveCondition.new(label: condition_label(resource.filter_by_name(name), value), params: params_with(filters: { name => nil }))
      end
      conditions.unshift(ActiveCondition.new(label: "検索語: #{q}", params: params_with(q: nil))) if q
      conditions
    end

    # いまの条件をすべて文にしたもの（操作ページの「対象」に出す。セグメントやチップの条件も含める）
    def condition_labels
      labels = filters.map { |name, value| condition_label(resource.filter_by_name(name), value) }
      q ? ["検索語: #{q}", *labels] : labels
    end

    # 条件をすべて外した引数（並べ替えは残す）
    def cleared_params
      state.slice(:sort, :direction)
    end

    # その列で並べているときの向き（:asc / :desc）。並べ替えを選んでいないときは、既定の並び（新しい順など）の列に付ける
    def sorted_direction(column)
      current = current_sort || default_sort
      return unless column.sort && current

      current.last if current.first.to_s == column.sort.to_s
    end

    # 列の見出しを押したときの引数。同じ列なら向きを入れ替え、別の列なら昇順から
    def sort_params(column)
      direction = sorted_direction(column) == :asc ? 'desc' : 'asc'
      params_with(sort: column.sort.to_s, direction:)
    end

    def page_params(number)
      state.merge(page: number)
    end

    # 「2 / 79」。続きを読み込んだ範囲なら「1–3 / 79」
    def page_label
      "#{[page, last_page].uniq.join('–')} / #{total_pages}"
    end

    # 続きを読み込んでいく一覧の行き先。1 ページ分の続き・次の範囲（窓の上限まで読んだとき）・前の範囲（途中から始まるとき）。なければ nil
    def continue_params
      page_params(page).merge(through: last_page + 1) if last_page < total_pages && !page_window.full?
    end

    def next_range_params
      page_params(last_page + 1) if last_page < total_pages && page_window.full?
    end

    def previous_range_params
      page_params([page - PageWindow::MAX_PAGES, 1].max) if page > 1
    end

    private

    attr_reader :scope, :counter

    # セグメントの条件と、チップと同じ値の条件は、ボタンの押下状態で見えている
    def shown_as_button?(name, value)
      return true if list.segment&.filter.to_s == name

      list.chips.any? { |chip| chip.filter.to_s == name && chip.value == value.to_s }
    end

    # 「分類: 東方アレンジ」「動画: ニコニコあり」（値は ResourceIndexQuery#active_filters で整えたもの）
    def condition_label(filter, value)
      # 参照の値は利用者のデータの名前なので、たまたまフィルターの名前で始まっても前置きを省かない
      return "#{filter.label}: #{filter.lookup.call(value) || value}" if filter.type == :reference
      return condition_text(filter, Array(value).map { |item| option_label(filter, item) }.join('・')) unless value.is_a?(Hash)

      parts = value.map { |key, presence| "#{option_label(filter, key)}#{presence == 'present' ? 'あり' : 'なし'}" }
      condition_text(filter, parts.join('・'))
    end

    # 「分類: 東方アレンジ」。選択肢の名前がフィルターの名前を含むとき（「曲なし」「読みなし」）は、それだけで通じるので前置きを付けない
    def condition_text(filter, text)
      text.to_s.start_with?(filter.label) ? text.to_s : "#{filter.label}: #{text}"
    end

    # 選択肢のキーは記号のものと文字列のものがある
    def option_label(filter, key)
      filter.options.find { |option, _label| option.to_s == key.to_s }&.last || key
    end

    # リソースの既定の並び（{ created_at: :desc } のように 1 列だけのとき）が一覧の列にあれば、その列と向き
    def default_sort
      order = resource.order
      return unless order.is_a?(Hash) && order.size == 1

      key, direction = order.first
      [key, direction.to_sym] if columns.any? { |column| column.sort.to_s == key.to_s }
    end
  end
end
