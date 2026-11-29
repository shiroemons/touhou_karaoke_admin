# frozen_string_literal: true

module Admin
  # アーティストの詳細のサークルピッカーに返す候補。
  #
  # - 当て方は一覧の検索と同じ SearchTerms（全角半角・ひらがなカタカナ・波線の揺れを吸収する）
  # - 並びは、同じ名前（Circle.same_name_key が一致）→ 前方一致 → 部分一致、それぞれ名前順。最大 LIMIT 件
  # - 検索語が空なら名前順の先頭 LIMIT 件（フォーカスしただけで「選ぶリスト」として出す）
  # - 同じ名前のサークルがどこにもなく、作れるときだけ、末尾に「新規」を 1 つ付ける。出すかどうかはサーバーだけが決める
  class CircleOptions
    LIMIT = 20

    def initialize(query, allow_create:)
      @query = query.to_s.squish
      @allow_create = allow_create
    end

    def to_a
      circles = matched_circles
      counts = artist_counts(circles)
      options = circles.map { |circle| existing_option(circle, counts) }
      new_option ? options + [new_option] : options
    end

    private

    attr_reader :query, :allow_create

    def key
      @key ||= Circle.same_name_key(query)
    end

    def same_name_circle
      return @same_name_circle if defined?(@same_name_circle)

      @same_name_circle = Circle.find_same_name(query)
    end

    def matched_circles
      return Circle.order(:name, :id).limit(LIMIT).to_a if query.empty?

      found = SearchTerms.patterns(query).reduce(Circle.all) do |scope, patterns|
        scope.where(Circle.sanitize_sql_array(['circles.name ILIKE ANY (ARRAY[?])', patterns]))
      end.to_a
      # 同じ名前のサークルは、検索語の当たり方によらず先頭に出す（「新規」を出さない理由を見せる）
      found.unshift(same_name_circle) if same_name_circle && found.none? { |circle| circle.id == same_name_circle.id }
      found.sort_by { |circle| [rank(circle), circle.name, circle.id] }.first(LIMIT)
    end

    def rank(circle)
      circle_key = Circle.same_name_key(circle.name)
      return 0 if circle_key == key
      return 1 if circle_key.start_with?(key)

      2
    end

    def artist_counts(circles)
      DisplayArtistsCircle.where(circle_id: circles.map(&:id)).group(:circle_id).count
    end

    # 似た名前を見分けやすいように、付いているアーティストの数を添える
    def existing_option(circle, counts)
      artists_count = counts.fetch(circle.id, 0)
      { id: circle.id, name: circle.name, artists_count: }
    end

    def new_option
      return if query.empty? || key.empty? || !allow_create || query.length > Circle::NAME_MAX_LENGTH || same_name_circle

      { new: true, name: query }
    end
  end
end
