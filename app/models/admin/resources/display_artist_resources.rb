# frozen_string_literal: true

module Admin
  module Resources
    module DisplayArtistResources
      private

      def display_artist
        resource(
          key: :display_artist,
          model: DisplayArtist,
          label: 'アーティスト',
          # 種別は配信曲と同じ短い名前で前に付ける（「[JOYSOUND(うたスキ)]」だとスマホのパンくずで名前が切れる）
          title: ->(record) { "[#{Admin::Badges.kind(record.karaoke_type).label}] #{record.name}" },
          edit_label: '読み・URL を編集',
          # 詳細の先読み。曲は詳細が件数と直近 5 曲を自分で引くので入れない（入れると全曲を読んで捨てる）
          includes: %i[circles],
          order: { created_at: :desc },
          search: %i[name name_reading],
          filters: [
            karaoke_type_filter,
            association_presence_filter(:circles, label: 'サークル', association: :circles),
            filter(:circle_setup, label: 'サークル設定', type: :radio, options: { missing: 'サークル未設定（曲あり）' }) do |scope, value|
              value == 'missing' ? scope.circle_missing_with_songs : scope
            end,
            association_presence_filter(:songs, label: '曲', association: :songs),
            presence_filter(:name_reading, label: '読み', present_label: '読みあり', blank_label: '読みなし')
          ],
          # サークルは項目に入れない（付け替えは履歴を残す専用の口 DisplayArtistsController#circles だけで受ける）
          fields: [
            field(:karaoke_type, label: 'カラオケ種別', readonly: true),
            field(:name, label: 'アーティスト名', readonly: true),
            field(:name_reading, label: 'アーティスト名読み'),
            field(:url, label: 'URL', type: :url)
          ],
          list: display_artist_list,
          operations: [
            operation('DAMアーティスト読みを補完', key: :fetch_dam_artist, method_name: :fill_dam_artist_readings, group: '外部取得', async: true, repeat_while_created: true, max_attempts: 3, confirmation: '外部サイトへアクセスしてDAMアーティスト読みを補完します。実行しますか？'),
            operation('JOYSOUNDアーティスト読みを補完', key: :fetch_joysound_artist, method_name: :fill_joysound_artist_readings, group: '外部取得', async: true, repeat_while_created: true, max_attempts: 3, confirmation: '外部サイトへアクセスしてJOYSOUNDアーティスト読みを補完します。実行しますか？'),
            operation('うたスキアーティストを登録', key: :fetch_joysound_music_post_artist, method_name: :register_joysound_music_post_artists, group: '外部取得', async: true, repeat_while_created: true, max_attempts: 3, confirmation: '外部サイトへアクセスしてうたスキアーティストを登録します。実行しますか？'),
            operation(
              '先頭の名前からサークルを紐づけ',
              handler: :link_leading_name_circles,
              group: 'サークル',
              response: :download,
              description: "サークルのないアーティストのうち、先頭の名前（「feat.」「×」「&」「（」などの前まで）が「#{LeadingNameCircle::NAMES.join('」「')}」のものに、同じ名前のサークルを紐づけます。" \
                           '手でサークルを外したものも対象になります。',
              confirmation: 'サークルのないアーティストに、先頭の名前と同じサークルを紐づけます。実行しますか？',
              inputs: [
                { name: :dry_run, label: 'プレビューのみ', description: '紐づけず対象をTSVで確認する', type: :checkbox, checked: true, required: false }
              ]
            ),
            operation('URLを検証', handler: :validate_display_artist_urls, group: '検証・削除', response: :download, confirmation: 'アーティストURLを検証します。実行しますか？'),
            operation(
              '無効なアーティストを削除',
              handler: :cleanup_invalid_display_artists,
              group: '検証・削除',
              response: :download,
              confirmation: 'URLが無効なアーティストを削除します。実行しますか？',
              inputs: [
                { name: :dry_run, label: 'プレビューのみ', description: '削除せず対象をTSVで確認する', type: :checkbox, checked: true, required: false }
              ]
            ),
            operation(
              '孤立アーティストを削除',
              handler: :cleanup_orphan_display_artists,
              group: '検証・削除',
              response: :download,
              confirmation: '楽曲が紐づいていないアーティストを削除します。実行しますか？',
              # ホームの「孤立アーティスト」と同じ件数を、消す前に見せる
              metric: :orphan_artists,
              inputs: [
                { name: :dry_run, label: 'プレビューのみ', description: '削除せず対象を確認する', type: :checkbox, checked: true, required: false },
                { name: :export_tsv, label: '削除結果TSV', description: '削除したアーティストをTSVで出力する', type: :checkbox, checked: true, required: false }
              ]
            )
          ]
        )
      end
    end
  end
end
