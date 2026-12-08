# frozen_string_literal: true

module Admin
  module Resources
    # DAM候補の一覧の定義（DAMアーティストURLとタブの組）。リソースの定義が長くなりすぎないよう分けておく
    module DamSongList
      private

      def dam_song_list
        list(
          search_placeholder: 'タイトル・アーティスト名',
          tabs: %i[dam_song dam_artist_url],
          columns: [
            column(:title, label: 'タイトル', priority: :primary, sort: :title, cell: :dam_song_title, width: :main),
            column(:registration, label: '登録', priority: :primary, cell: :dam_song_registration),
            column(:created_at, label: '取得日', sort: :created_at, format: :date, width: :date)
          ],
          chips: [chip(metric: :unregistered_dam_songs, label: '未登録')],
          # アーティスト名と登録済みの配信曲は、相関サブクエリで 1 回の SELECT に入れる（先読みのクエリを増やさない）。
          # 配信曲は DamSong.registered と同じ条件（DAM の配信曲との URL 一致）の最初の 1 件。
          # モデルのメソッドと名前が重なると 1 行ずつ引いてしまうので、別名に list_ を付ける
          # songs.url <> '' は、URL の部分索引（url が空でない曲だけ）を使うための条件。ないと 1 行ごとに songs を全件読み、後ろのページほど遅い
          select: {
            list_artist_name: 'SELECT display_artists.name FROM display_artists WHERE display_artists.id = dam_songs.display_artist_id',
            list_song_id: <<~SQL.squish
              SELECT songs.id FROM songs
              WHERE songs.karaoke_type = 'DAM' AND songs.url = dam_songs.url AND songs.url <> ''
              ORDER BY songs.created_at, songs.id LIMIT 1
            SQL
          },
          includes: []
        )
      end
    end
  end
end
