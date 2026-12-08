# frozen_string_literal: true

module Admin
  module Resources
    # ミュージックポストの一覧の定義。リソースの定義が長くなりすぎないよう分けておく
    module JoysoundMusicPostList
      private

      def joysound_music_post_list
        list(
          search_placeholder: 'タイトル・アーティスト',
          columns: [
            column(:title, label: 'タイトル', priority: :primary, sort: :title, cell: :music_post_title, width: :main),
            column(:remaining, label: '残り', priority: :primary, cell: :music_post_remaining),
            column(:delivery_deadline_on, label: '配信期限', sort: :delivery_deadline_on, cell: :music_post_deadline, width: :date),
            column(:registration, label: '配信曲', priority: :wide, cell: :music_post_registration)
          ],
          # 期限の 2 つのチップは同じフィルターの別の値（押すと入れ替わる）。区切りが 6 つあってセグメントは 375 幅に収まらないため、残りは＋条件に置く
          chips: [
            chip(metric: :expired_music_posts, label: '期限切れ'),
            chip(metric: :music_posts_within_30_days, label: '30日以内'),
            chip(metric: :unregistered_music_posts, label: '未登録')
          ],
          more: { delivery_deadline_on: %w[days_31_to_90 over_90_days active], joysound_url: %w[blank] },
          summary: :joysound_music_post,
          # 登録済みの配信曲は JoysoundMusicPost.registered と同じ条件（うたスキの配信曲との JOYSOUND URL 一致）の最初の 1 件を
          # 相関サブクエリで 1 回の SELECT に入れる。モデルのメソッドと名前が重なると 1 行ずつ引くので別名に list_ を付ける
          # songs.url <> '' は、URL の部分索引（url が空でない曲だけ）を使うための条件。ないと 1 行ごとに songs を全件読み、後ろのページほど遅い
          select: {
            list_song_id: <<~SQL.squish
              SELECT songs.id FROM songs
              WHERE songs.karaoke_type = 'JOYSOUND(うたスキ)' AND songs.url = joysound_music_posts.joysound_url AND songs.url <> ''
              ORDER BY songs.created_at, songs.id LIMIT 1
            SQL
          },
          includes: []
        )
      end
    end
  end
end
