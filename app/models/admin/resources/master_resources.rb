# frozen_string_literal: true

module Admin
  module Resources
    module MasterResources
      private

      def original
        resource(
          key: :original,
          model: Original,
          label: '原作',
          title: :title,
          includes: %i[original_songs],
          order: original_default_order,
          search: %i[title short_title],
          filters: [
            exact_filter(:original_type, label: '種別', options: original_type_options)
          ],
          fields: [
            field(:code, label: 'コード', readonly: true),
            field(:title, label: '作品名', readonly: true),
            field(:short_title, label: '短縮タイトル', readonly: true),
            field(:original_type, label: '種別', readonly: true),
            field(:series_order, label: 'シリーズ順', readonly: true)
          ],
          list: original_list
        )
      end

      def original_song
        resource(
          key: :original_song,
          model: OriginalSong,
          label: '原曲',
          title: ->(record) { "[#{record.original&.short_title}] #{record.title}" },
          includes: %i[original],
          order: { code: :asc },
          search: [:title],
          filters: original_song_filters,
          fields: [
            field(:code, label: 'コード', readonly: true),
            field(:original_code, label: '原作', readonly: true),
            field(:title, label: '原曲名', readonly: true),
            field(:composer, label: '作曲者', readonly: true),
            field(:track_number, label: 'トラック番号', readonly: true),
            field(:is_duplicate, label: '重複フラグ', readonly: true)
          ],
          list: original_song_list
        )
      end

      def karaoke_delivery_model
        resource(
          key: :karaoke_delivery_model,
          model: KaraokeDeliveryModel,
          label: '配信機種',
          title: :name,
          order: { order: :asc },
          search: [:name],
          filters: [delivery_karaoke_type_filter],
          fields: [
            field(:name, label: '機種名'),
            # うたスキの機種もあるので、編集で種別が書き換わらないように選択肢に入れる
            field(:karaoke_type, label: 'カラオケ種別', type: :select, options: %w[DAM JOYSOUND JOYSOUND(うたスキ)]),
            field(:order, label: '表示順', type: :number)
          ],
          list: karaoke_delivery_model_list,
          operations: [
            operation('上へ移動', method_name: :move_higher, scope: :member, group: '並び替え'),
            operation('下へ移動', method_name: :move_lower, scope: :member, group: '並び替え'),
            operation('先頭へ移動', method_name: :move_to_top, scope: :member, group: '並び替え'),
            operation('末尾へ移動', method_name: :move_to_bottom, scope: :member, group: '並び替え')
          ]
        )
      end

      def circle
        resource(
          key: :circle,
          model: Circle,
          label: 'サークル',
          title: :name,
          # 詳細の先読み。曲は詳細が件数だけを数えるので入れない（入れると全曲を読んで捨てる）
          includes: %i[display_artists],
          order: { name: :asc },
          search: [:name],
          filters: [
            association_presence_filter(:display_artists, label: 'アーティスト', association: :display_artists),
            association_presence_filter(:songs, label: '曲', association: :songs),
            # アーティストも曲もないサークル。ホームの「掃除候補」と同じ名前で呼ぶ
            filter(:deletion_candidate, label: '空のサークル', type: :radio, options: { only: '空のサークル' }) do |scope, value|
              case value
              when 'only'
                scope.deletion_candidates
              else
                scope
              end
            end
          ],
          fields: [
            field(:name, label: 'サークル名')
          ],
          list: circle_list
        )
      end
    end
  end
end
