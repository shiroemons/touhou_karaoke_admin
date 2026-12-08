# frozen_string_literal: true

module Admin
  module Resources
    # JOYSOUND候補の一覧の定義。リソースの定義が長くなりすぎないよう分けておく
    module JoysoundSongList
      private

      def joysound_song_list
        list(
          search_placeholder: 'タイトル・アーティスト',
          columns: [
            # 対応サービスは、ある候補がごく一部なので列にせず、タイトルの下にバッジで出す（列にすると、ほぼ全行が「—」で幅だけを取る）
            column(:display_title, label: '表示タイトル', priority: :primary, sort: :display_title, cell: :joysound_song_title, width: :main),
            column(:registration, label: '登録', priority: :primary, cell: :joysound_song_registration),
            column(:created_at, label: '取得日', sort: :created_at, format: :date, width: :date)
          ],
          chips: [
            chip(:song_registration, :unregistered, label: '未登録'),
            chip(:service_enabled, :home_karaoke, label: '家庭用対応')
          ],
          more: { service_enabled: %w[smartphone both none] },
          # 登録済みの配信曲は JoysoundSong.registered と同じ条件（JOYSOUND の配信曲との URL 一致）の最初の 1 件を
          # 相関サブクエリで 1 回の SELECT に入れる。モデルのメソッドと名前が重なると 1 行ずつ引くので別名に list_ を付ける
          # songs.url <> '' は、URL の部分索引（url が空でない曲だけ）を使うための条件。ないと 1 行ごとに songs を全件読み、後ろのページほど遅い
          select: {
            list_song_id: <<~SQL.squish
              SELECT songs.id FROM songs
              WHERE songs.karaoke_type = 'JOYSOUND' AND songs.url = joysound_songs.url AND songs.url <> ''
              ORDER BY songs.created_at, songs.id LIMIT 1
            SQL
          },
          includes: []
        )
      end
    end
  end
end
