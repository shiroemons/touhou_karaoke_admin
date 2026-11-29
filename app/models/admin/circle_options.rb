# frozen_string_literal: true

module Admin
  # アーティストの詳細のサークルピッカーに返す候補。
  #
  # - 当て方は一覧の検索と同じ SearchTerms（全角半角・ひらがなカタカナ・波線の揺れを吸収する）に、
  #   「検索語に含まれるサークル」を足す（アーティスト名「漢の幽閉サテライト」を貼ったら「幽閉サテライト」を出す）
  # - 並びは、同じ名前（Circle.same_name_key が一致）→ 検索語に含まれる → 前方一致 → 部分一致、それぞれ名前順。最大 LIMIT 件
  # - 検索語が空なら、アーティスト名（near）に含まれるサークルを先に（near: true を付ける）、残りを名前順で LIMIT 件まで
  # - 同じ名前のサークルがどこにもなく、作れるときだけ、末尾に「新規」を 1 つ付ける。出すかどうかはサーバーだけが決める
  class CircleOptions
    LIMIT = 20
    # 「含まれる」で当てるサークル名のキーの最短の長さ。短い名前は、どんな語にも含まれてしまう
    MIN_CONTAINED_KEY_LENGTH = 3

    def initialize(query, allow_create:, near: nil)
      @query = query.to_s.squish
      @near = near.to_s.squish
      @allow_create = allow_create
    end

    def to_a
      circles = matched_circles
      counts = artist_counts(circles)
      options = circles.map { |circle| existing_option(circle, counts) }
      new_option ? options + [new_option] : options
    end

    private

    attr_reader :query, :near, :allow_create

    def key
      @key ||= Circle.same_name_key(query)
    end

    # サークル名のキー。サークルは数百件なので、名前だけを読んで Ruby で比べる（Circle.find_same_name と同じやり方）
    def circle_keys
      @circle_keys ||= Circle.pluck(:id, :name).to_h { |id, name| [id, Circle.same_name_key(name)] }
    end

    def same_name_circle_id
      return @same_name_circle_id if defined?(@same_name_circle_id)

      @same_name_circle_id = key.empty? ? nil : circle_keys.key(key)
    end

    def contained_circle_ids(text_key)
      return [] if text_key.empty?

      circle_keys.filter_map { |id, circle_key| id if circle_key.length >= MIN_CONTAINED_KEY_LENGTH && text_key.include?(circle_key) }
    end

    def matched_circles
      return near_first_circles if query.empty?

      found = SearchTerms.patterns(query).reduce(Circle.all) do |scope, patterns|
        scope.where(Circle.sanitize_sql_array(['circles.name ILIKE ANY (ARRAY[?])', patterns]))
      end
      # 同じ名前と、検索語に含まれるサークルは、検索語の当たり方によらず入れる
      extra_ids = [same_name_circle_id, *contained_circle_ids(key)].compact
      circles = Circle.where(id: found.select(:id)).or(Circle.where(id: extra_ids)).to_a
      circles.sort_by { |circle| [rank(circle), circle.name, circle.id] }.first(LIMIT)
    end

    def rank(circle)
      circle_key = circle_keys.fetch(circle.id) { Circle.same_name_key(circle.name) }
      return 0 if circle_key == key
      return 1 if circle_key.length >= MIN_CONTAINED_KEY_LENGTH && key.include?(circle_key)
      return 2 if circle_key.start_with?(key)

      3
    end

    # 検索語が空のときだけ使う。打ち始めたら、検索語での並びに任せる
    def near_ids
      @near_ids ||= query.empty? ? contained_circle_ids(Circle.same_name_key(near)).to_set : Set.new
    end

    def near_first_circles
      near_circles = Circle.where(id: near_ids.to_a).order(:name, :id).limit(LIMIT).to_a
      rest = Circle.where.not(id: near_ids.to_a).order(:name, :id).limit(LIMIT - near_circles.size).to_a
      near_circles + rest
    end

    def artist_counts(circles)
      DisplayArtistsCircle.where(circle_id: circles.map(&:id)).group(:circle_id).count
    end

    # 似た名前を見分けやすいように、付いているアーティストの数を添える。アーティスト名に近いものには near を付ける
    def existing_option(circle, counts)
      option = { id: circle.id, name: circle.name, artists_count: counts.fetch(circle.id, 0) }
      near_ids.include?(circle.id) ? option.merge(near: true) : option
    end

    def new_option
      return if query.empty? || key.empty? || !allow_create || query.length > Circle::NAME_MAX_LENGTH || same_name_circle_id

      { new: true, name: query }
    end
  end
end
