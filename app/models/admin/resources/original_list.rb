# frozen_string_literal: true

module Admin
  module Resources
    # 原作の新しい一覧の定義（原曲とタブの組）と、種別の日本語表記。リソースの定義が長くなりすぎないよう分けておく
    module OriginalList
      # 画面では「01. 」のような番号を外した名前で出す
      def self.type_label(original_type)
        Categorizable::ORIGINAL_TYPE.fetch(original_type.to_sym).sub(/\A\d+\.\s*/, '')
      end

      private

      # フィルターの選択肢（値 => 日本語の名前）。並びは番号順
      def original_type_options
        Categorizable::ORIGINAL_TYPE.keys.index_with { |type| OriginalList.type_label(type) }.transform_keys(&:to_s)
      end

      # 既定の並び。シリーズ順は種別ごとに 1 から数えるので、種別を番号順（Windows作品 → PC-98作品 → …）にまとめてから並べる
      def original_default_order
        # 種別のキーは英小文字と _ だけの定数なので、そのまま SQL の文字列にできる（定義を組むときに DB へつながない）
        types = Categorizable::ORIGINAL_TYPE.keys.map { |type| "'#{type}'" }.join(', ')
        Arel.sql("array_position(ARRAY[#{types}]::text[], originals.original_type::text), originals.series_order")
      end

      def original_list
        list(
          # 原作は 100 件ほどなので全件を 1 ページに出し、検索窓もページ送りも置かない（ヘッダーの検索窓は残る）
          searchable: false,
          per_page: 200,
          tabs: %i[original_song original],
          columns: [
            column(:title, label: '原作', priority: :primary, sort: :title, cell: :original_name, width: :main),
            column(:original_type, label: '種別', priority: :primary, cell: :original_type),
            column(:series_order, label: 'シリーズ順', sort: :series_order, cell: :original_series_order, align: :end, width: :code),
            column(:original_songs_total, label: '原曲数', cell: :original_original_songs_count, align: :end, width: :code)
          ],
          more: { original_type: original_type_options.keys },
          # 原曲数は相関サブクエリで 1 回の SELECT に入れる
          select: {
            original_songs_total: 'SELECT COUNT(*) FROM original_songs WHERE original_songs.original_code = originals.code'
          }
        )
      end
    end
  end
end
