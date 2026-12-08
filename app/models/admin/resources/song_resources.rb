# frozen_string_literal: true

module Admin
  module Resources
    module SongResources
      private

      def song
        resource(
          key: :song,
          model: Song,
          label: '配信曲',
          # 種別は短い名前で前に付ける（「[JOYSOUND(うたスキ)]」だとスマホのパンくずで曲名が切れて種別しか残らない）
          title: ->(record) { "[#{Admin::Badges.kind(record.karaoke_type).label}] #{record.title}" },
          # 編集できるのは外部リンクの URL だけ（曲名などは取得したデータのまま）
          edit_label: '外部リンクを編集',
          includes: [:display_artist, { original_songs: :original }],
          order: { created_at: :desc },
          search: [:title, :title_reading, :song_number, { display_artist: %i[name name_reading], original_songs: [:title] }],
          filters: [
            karaoke_type_filter,
            # アーティストの一覧の「曲数」から、そのアーティストの配信曲へ絞って移る
            reference_filter(:display_artist_id, label: 'アーティスト', model: DisplayArtist, title: :name),
            # 原曲の一覧の「使用曲数」から、その原曲を使っている配信曲へ絞って移る
            reference_filter(:original_song_code, label: '原曲', model: OriginalSong, title: :title, key: :code) do |scope, value|
              scope.where(id: SongsOriginalSong.where(original_song_code: value).select(:song_id))
            end,
            # 使用曲数のグラフから、その原作の原曲を使っている配信曲へ絞って移る。続き物は短縮名が同じなので、正式な名前で出す
            reference_filter(:original_code, label: '原作', model: Original, title: :title, key: :code) do |scope, value|
              scope.where(id: SongsOriginalSong.joins(:original_song).where(original_songs: { original_code: value }).select(:song_id))
            end,
            filter(:original_link, label: '原曲紐付け', type: :radio, options: { linked: 'あり', missing: 'なし' }) do |scope, value|
              case value
              when 'linked'
                scope.with_original_songs
              when 'missing'
                scope.missing_original_songs
              else
                scope
              end
            end,
            filter(
              :original_category,
              label: '分類',
              type: :radio,
              options: { touhou_arrange: '東方アレンジ', original_or_other: 'オリジナル・その他', missing: '未紐付け' }
            ) do |scope, value|
              case value
              when 'touhou_arrange'
                scope.touhou_arrange
              when 'original_or_other'
                scope.original_or_other
              when 'missing'
                scope.missing_original_songs
              else
                scope
              end
            end,
            filter(:created_since, label: '追加日', type: :radio, options: { last_7_days: '直近7日' }) do |scope, value|
              value == 'last_7_days' ? scope.created_since(7.days.ago) : scope
            end,
            video_service_filter,
            music_service_filter
          ],
          fields: [
            field(:karaoke_type, label: 'カラオケ種別', readonly: true),
            field(:song_number, label: '曲番号', readonly: true),
            field(:title, label: 'タイトル', readonly: true),
            field(:title_reading, label: 'タイトル読み', readonly: true),
            field(:display_artist_id, label: 'アーティスト', readonly: true),
            field(:url, label: 'URL', readonly: true),
            song_service_url_field(:youtube_url, label: 'YouTube URL'),
            song_service_url_field(:nicovideo_url, label: 'ニコニコ動画 URL'),
            song_service_url_field(:apple_music_url, label: 'Apple Music URL'),
            song_service_url_field(:youtube_music_url, label: 'YouTube Music URL'),
            song_service_url_field(:spotify_url, label: 'Spotify URL'),
            song_service_url_field(:line_music_url, label: 'LINE MUSIC URL')
          ],
          list: song_list,
          operations: [
            operation('楽曲TSVをエクスポート', handler: :export_songs, group: 'TSV入出力', selection: :list, response: :download),
            operation('原曲未紐付けTSVをエクスポート', handler: :export_missing_original_songs, group: 'TSV入出力', response: :download),
            operation('原曲付き楽曲TSVをインポート', handler: :import_songs_with_original_songs, group: 'TSV入出力', inputs: [{ name: :tsv_file, label: 'TSVファイル', type: :file, accept: 'text/tab-separated-values' }]),
            operation('DAM候補を配信曲へ登録', key: :fetch_dam_songs, method_name: :register_dam_songs_from_candidates, group: '外部取得', async: true, repeat_while_created: true, max_attempts: 3, confirmation: '外部サイトへアクセスしてDAM候補を配信曲へ登録します。実行しますか？'),
            operation('DAM配信機種を再同期', key: :update_dam_delivery_models, method_name: :sync_dam_delivery_models, group: '外部取得', async: true, confirmation: '外部サイトへアクセスしてDAM配信機種を再同期します。実行しますか？'),
            operation('JOYSOUND候補を配信曲へ登録', key: :fetch_joysound_songs, method_name: :register_joysound_songs_from_candidates, group: '外部取得', async: true, repeat_while_created: true, max_attempts: 3, confirmation: '外部サイトへアクセスしてJOYSOUND候補を配信曲へ登録します。実行しますか？'),
            operation('ミュージックポストを配信曲へ登録', handler: :fetch_joysound_music_post_song, group: 'ミュージックポスト', async: true, repeat_while_created: true, max_attempts: 3, confirmation: '外部サイトへアクセスしてミュージックポストを配信曲へ登録します。実行しますか？'),
            operation(
              'うたスキ重複曲を整理',
              handler: :reconcile_joysound_song_duplicates,
              group: '検証・整理',
              async: true,
              confirmation: '同じ曲URL・タイトルのうたスキ曲を既存データへ統合し、重複曲を削除します。実行しますか？',
              inputs: [
                { name: :dry_run, label: 'プレビューのみ', description: '削除・更新せず対象件数を確認する', type: :checkbox, checked: true, required: false }
              ]
            ),
            operation('ミュージックポストURLを検証', handler: :refresh_joysound_music_post_song, group: 'ミュージックポスト', async: true, confirmation: '外部サイトへアクセスして無効な楽曲を削除します。実行しますか？'),
            operation('うたスキ配信期限を反映', handler: :update_joysound_music_post_delivery_deadline_dates, group: 'ミュージックポスト', async: true, confirmation: '配信期限を一括更新します。実行しますか？')
          ]
        )
      end

      # 外部リンクの入力欄。入力例は一括編集の表と同じものを出す（画面ごとに例が違うと、どちらの形が正しいか迷う）。
      # 例はサービスごとの正しい形にしておく（YouTube は watch?v=、ニコニコ動画は watch/sm…。検索用データを作るときにこの形から動画 ID を取る）
      def song_service_url_field(name, label:)
        field(name, label:, type: :url, placeholder: Admin::KaraokeSongUrlPlaceholderHelper::URL_PLACEHOLDERS.fetch(name.to_s))
      end
    end
  end
end
