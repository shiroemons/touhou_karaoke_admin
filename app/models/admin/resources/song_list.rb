# frozen_string_literal: true

module Admin
  module Resources
    # 配信曲の一覧の定義（列・セグメント・チップ・表示用の列）。リソースの定義が長くなりすぎないよう分けておく
    module SongList
      private

      def song_list
        list(
          # 375 の幅で切れない長さにする。読みと原曲名でも当たる（「など」に含める）
          search_placeholder: '曲名・アーティスト・曲番号など',
          columns: [
            column(:title, label: 'タイトル', priority: :primary, sort: :title, cell: :song_title, width: :title),
            column(:original_songs, label: '原曲', priority: :primary, cell: :song_originals, width: :text),
            column(:song_number, label: '曲番号', sort: :song_number, width: :code),
            column(:created_at, label: '追加日', sort: :created_at, format: :date, width: :date),
            column(:circles, label: 'サークル', priority: :wide, cell: :song_circles, width: :group),
            column(:services, label: '外部', priority: :wide, cell: :song_services, width: :icons)
          ],
          segment: segment(:karaoke_type, label: '種別', all_label: '全種別'),
          chips: [
            chip(metric: :original_missing, label: '原曲未紐付け'),
            chip(:created_since, :last_7_days, label: '直近7日の追加')
          ],
          more: { original_category: %w[touhou_arrange original_or_other] },
          # 一覧に出す原曲・サークルは、相関サブクエリで 1 回の SELECT に入れる（先読みのクエリを増やさない）
          select: {
            original_songs_count: 'SELECT COUNT(*) FROM songs_original_songs WHERE songs_original_songs.song_id = songs.id',
            first_original_song_title: <<~SQL.squish,
              SELECT original_songs.title FROM songs_original_songs
              JOIN original_songs ON original_songs.code = songs_original_songs.original_song_code
              WHERE songs_original_songs.song_id = songs.id ORDER BY songs_original_songs.created_at, original_songs.code LIMIT 1
            SQL
            circle_names: <<~SQL.squish
              SELECT string_agg(circles.name, '、' ORDER BY circles.name) FROM display_artists_circles
              JOIN circles ON circles.id = display_artists_circles.circle_id
              WHERE display_artists_circles.display_artist_id = songs.display_artist_id
            SQL
          },
          includes: [:display_artist],
          header_links: [
            { label: '他機種と照合', path: :admin_song_reconciliations_path },
            { label: '配信URL編集', path: :admin_karaoke_song_delivery_url_bulk_edit_path, pc_only: true }
          ],
          empty_links: %i[dam_song joysound_song joysound_music_post]
        )
      end
    end
  end
end
