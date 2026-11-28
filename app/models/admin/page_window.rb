# frozen_string_literal: true

module Admin
  # ページ送りの窓。一覧と一括編集 2 画面で同じ丸めを使う。
  # 要求されたページ番号を 1〜総ページ数に丸める（反映で行が減ったあとの戻り先が空のページにならないのと、
  # 大きすぎる番号で OFFSET があふれて 500 にならないように）。数でない値（配列など）は 1 ページ目として扱う
  class PageWindow
    attr_reader :total_count, :per_page

    def initialize(requested:, total_count:, per_page:)
      @requested = requested
      @total_count = total_count
      @per_page = per_page
    end

    def total_pages
      [(total_count.to_f / per_page).ceil, 1].max
    end

    def page
      requested_page = @requested.is_a?(String) || @requested.is_a?(Integer) ? @requested.to_i : 0
      requested_page = 1 unless requested_page.positive?
      [requested_page, total_pages].min
    end

    def offset
      (page - 1) * per_page
    end

    def paginate(scope)
      scope.offset(offset).limit(per_page)
    end
  end
end
