# frozen_string_literal: true

module Admin
  # ページ送りの窓。一覧と一括編集 2 画面で同じ丸めを使う。
  # 要求されたページ番号を 1〜総ページ数に丸める（反映で行が減ったあとの戻り先が空のページにならないのと、
  # 大きすぎる番号で OFFSET があふれて 500 にならないように）。数でない値（配列など）は 1 ページ目として扱う。
  # through を渡すと、page から through までを 1 つの窓にする（続きを読み込んでいく一覧。一括編集は渡さない）
  class PageWindow
    # 1 つの窓に入れるページ数の上限。超えた分は次の窓に分ける（URL の書き換えで、全件を 1 度に描かせないためでもある）
    MAX_PAGES = 20

    attr_reader :total_count, :per_page

    def initialize(requested:, total_count:, per_page:, through: nil)
      @requested = requested
      @through = through
      @total_count = total_count
      @per_page = per_page
    end

    def total_pages
      [(total_count.to_f / per_page).ceil, 1].max
    end

    def page
      page_number(@requested).clamp(1, total_pages)
    end

    # 窓の最後のページ。through がなければ page と同じ
    def last_page
      page_number(@through).clamp(page, [page + MAX_PAGES - 1, total_pages].min)
    end

    # これ以上は広げられない
    def full?
      last_page - page + 1 >= MAX_PAGES
    end

    def offset
      (page - 1) * per_page
    end

    # 窓の最初と最後の行が、全体の何件目か
    def first_position
      [offset + 1, total_count].min
    end

    def last_position
      [last_page * per_page, total_count].min
    end

    def paginate(scope)
      scope.offset(offset).limit((last_page - page + 1) * per_page)
    end

    # 窓の最後の 1 ページだけの窓。続きを読み込むときに、もう出ている行を送り直さない
    def tail
      self.class.new(requested: last_page, total_count:, per_page:)
    end

    private

    def page_number(value)
      value.is_a?(String) || value.is_a?(Integer) ? value.to_i : 0
    end
  end
end
