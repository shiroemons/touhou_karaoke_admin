# frozen_string_literal: true

module Admin
  module Resources
    # アーティストの一覧の定義。リソースの定義が長くなりすぎないよう分けておく
    module DisplayArtistList
      private

      def display_artist_list
        list(
          search_placeholder: 'アーティスト名・読み',
          columns: [
            column(:name, label: 'アーティスト', priority: :primary, sort: :name, cell: :display_artist_name, width: :main),
            column(:circles, label: 'サークル', priority: :primary, cell: :display_artist_circles),
            column(:karaoke_type, label: '種別', cell: :display_artist_kind, width: :code),
            column(:songs_count, label: '曲数', cell: :display_artist_songs_count, align: :end, width: :code),
            column(:created_at, label: '追加日', sort: :created_at, format: :date, priority: :wide, width: :date)
          ],
          segment: segment(:karaoke_type, label: '種別', all_label: '全種別', labels: { joysound: 'JOY' }),
          # 曲のないアーティストは、ホームの件数・削除の操作と同じ「孤立アーティスト」の名前のチップにする（押した先で同じものだと分かるように）
          chips: [
            chip(metric: :circle_missing, label: 'サークル未設定'),
            chip(:name_reading, :blank, label: '読みなし'),
            chip(metric: :orphan_artists, label: '孤立アーティスト')
          ],
          # 曲数とサークル名は、相関サブクエリで 1 回の SELECT に入れる（先読みのクエリを増やさない）。
          # サークル名は名前に出てこない区切り文字（chr(31)）でつないで、セルで分ける。並びは詳細と同じ紐付けた順
          select: {
            songs_count: 'SELECT COUNT(*) FROM songs WHERE songs.display_artist_id = display_artists.id',
            circle_names: <<~SQL.squish
              SELECT string_agg(circles.name, chr(31) ORDER BY display_artists_circles.created_at, display_artists_circles.id) FROM display_artists_circles
              JOIN circles ON circles.id = display_artists_circles.circle_id
              WHERE display_artists_circles.display_artist_id = display_artists.id
            SQL
          }
        )
      end
    end
  end
end
