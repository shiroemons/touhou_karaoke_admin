# frozen_string_literal: true

module Admin
  module Resources
    # サークルの新しい一覧の定義。リソースの定義が長くなりすぎないよう分けておく
    module CircleList
      private

      def circle_list
        list(
          search_placeholder: 'サークル名',
          columns: [
            column(:name, label: 'サークル', priority: :primary, sort: :name, cell: :circle_name, width: :main),
            column(:artists, label: 'アーティスト', priority: :primary, cell: :circle_artists),
            column(:songs_count, label: '曲数', cell: :circle_songs_count, align: :end, width: :code)
          ],
          chips: [chip(metric: :empty_circles, label: '空のサークル')],
          # アーティスト名と曲数は、相関サブクエリで 1 回の SELECT に入れる（先読みのクエリを増やさない）。
          # 名前は名前に出てこない区切り文字（chr(31)）でつないでセルで分ける。並びは詳細と同じ紐付けた順。
          # 曲数は同じ曲を 2 回数えないよう DISTINCT で数える。モデルに songs_count（件数を数える）があるので別名にする
          select: {
            artist_names: <<~SQL.squish,
              SELECT string_agg(display_artists.name, chr(31) ORDER BY display_artists_circles.created_at, display_artists_circles.id) FROM display_artists_circles
              JOIN display_artists ON display_artists.id = display_artists_circles.display_artist_id
              WHERE display_artists_circles.circle_id = circles.id
            SQL
            list_songs_count: <<~SQL.squish
              SELECT COUNT(DISTINCT songs.id) FROM songs
              JOIN display_artists_circles ON display_artists_circles.display_artist_id = songs.display_artist_id
              WHERE display_artists_circles.circle_id = circles.id
            SQL
          }
        )
      end
    end
  end
end
