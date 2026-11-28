# frozen_string_literal: true

module Admin
  module Resources
    # 原曲の新しい一覧の定義（原作とタブの組）。リソースの定義が長くなりすぎないよう分けておく
    module OriginalSongList
      private

      # 絞り込み。旧画面の欄と、新しい一覧の「＋条件」・チップ・参照の条件が使う
      def original_song_filters
        [
          boolean_filter(:is_duplicate, label: '重複フラグ', true_label: '重複のみ', false_label: '重複以外'),
          association_exact_filter(:original_type, label: '原作種別', association: :original, column: :original_type, options: original_type_options),
          # 原作の一覧の「原曲数」から、その原作の原曲へ絞って移る
          reference_filter(:original_code, label: '原作', model: Original, title: :short_title, key: :code),
          association_presence_filter(:songs, label: '使用曲', association: :songs)
        ]
      end

      def original_song_list
        list(
          search_placeholder: '原曲名',
          tabs: %i[original_song original],
          columns: [
            column(:title, label: '原曲', priority: :primary, sort: :title, cell: :original_song_name, width: :main),
            column(:songs_used, label: '使用曲数', priority: :primary, cell: :original_song_songs_count, align: :end, width: :code),
            column(:track_number, label: 'No.', format: :number, align: :end, width: :code),
            column(:composer, label: '作曲者', priority: :wide),
            column(:code, label: 'コード', sort: :code, priority: :wide, width: :code)
          ],
          chips: [chip(:songs, :blank, label: '使われていない')],
          more: { is_duplicate: %w[true_value] },
          # 原作の短縮名と使用曲数は、相関サブクエリで 1 回の SELECT に入れる（先読みのクエリを増やさない）。
          # 短縮名は、モデルの original_short_title（原作を引く）と名前が重ならないよう別名にする。
          # 使用曲数は配信曲との紐付けの数（同じ曲は 1 原曲に 1 回だけ紐付く）
          select: {
            list_original_short_title: 'SELECT originals.short_title FROM originals WHERE originals.code = original_songs.original_code',
            songs_used: 'SELECT COUNT(*) FROM songs_original_songs WHERE songs_original_songs.original_song_code = original_songs.code'
          },
          includes: []
        )
      end
    end
  end
end
