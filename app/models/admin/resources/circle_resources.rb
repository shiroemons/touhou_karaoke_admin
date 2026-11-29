# frozen_string_literal: true

module Admin
  module Resources
    # サークルのリソースの定義。操作（空のサークルを削除）が入って MasterResources が長くなりすぎたので分ける
    module CircleResources
      private

      def circle
        resource(
          key: :circle,
          model: Circle,
          label: 'サークル',
          title: :name,
          edit_label: '名前を編集',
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
          list: circle_list,
          operations: [
            operation(
              '空のサークルを削除',
              handler: :cleanup_empty_circles,
              description: 'アーティストも曲も紐づいていないサークル（空のサークル）を削除します。必要に応じて削除対象をTSVで出力できます。',
              group: '検証・削除',
              response: :download,
              confirmation: 'アーティストも曲も紐づいていないサークルを削除します。実行しますか？',
              # ホームの「空のサークル」と同じ件数を、消す前に見せる
              metric: :empty_circles,
              inputs: [
                { name: :dry_run, label: 'プレビューのみ', description: '削除せず対象を確認する', type: :checkbox, checked: true, required: false },
                { name: :export_tsv, label: '削除結果TSV', description: '削除したサークルをTSVで出力する', type: :checkbox, checked: true, required: false }
              ]
            )
          ]
        )
      end
    end
  end
end
