# frozen_string_literal: true

module Admin
  # 更新（全体更新とレーン）で自動実行する手順の定義。単発の操作（URL から 1 件追加・保守用のまとめ実行・TSV 入出力など）は
  # ここに持たず、対象の一覧から実行する
  class WorkflowDefinition
    Step = Data.define(:key, :resource_key, :operation_key, :note)
    Branch = Data.define(:key, :label, :steps)
    Stage = Data.define(:key, :label, :parallel, :branches)
    Definition = Data.define(:key, :label, :description, :stages) do
      def branches = stages.flat_map(&:branches)
    end

    # レーン（Branch）ごとに、増減を数える配信曲の種別。全体更新では JOYSOUND と DAM が並列に走るため、
    # テーブル全体の増減ではなく種別ごとに数えないとレーンの結果が混ざる
    LANE_KARAOKE_TYPES = {
      'music_post' => 'JOYSOUND(うたスキ)',
      'joysound' => 'JOYSOUND',
      'dam' => 'DAM'
    }.freeze

    class << self
      def all
        definitions.index_by(&:key)
      end

      def fetch(key)
        all.fetch(key.to_s)
      end

      # レーン（Branch）の表示名。全体更新とレーン単体のフローは同じ Branch を使うので、そこから引く
      def lane_label(lane_key)
        lane(lane_key).label
      end

      def lane(lane_key)
        @lanes ||= definitions.flat_map(&:branches).index_by(&:key).freeze
        @lanes.fetch(lane_key.to_s)
      end

      # 更新で自動実行する操作か（一覧の操作の案内から外すのに使う）
      def operation_pair?(resource_key, operation_key)
        operation_pairs.include?([resource_key.to_s, operation_key.to_s])
      end

      def definitions
        [
          full_workflow,
          music_post_workflow,
          joysound_workflow,
          dam_workflow
        ]
      end

      private

      def operation_pairs
        [music_post_branch, joysound_branch, dam_branch].flat_map do |branch|
          branch.steps.map { |step| [step.resource_key, step.operation_key] }
        end
      end

      def full_workflow
        Definition.new(
          key: 'full',
          label: '全体更新',
          description: 'うたスキを先に処理し、その後JOYSOUNDとDAMを並列実行します。',
          stages: [
            Stage.new(key: 'music_post', label: 'うたスキ', parallel: false, branches: [music_post_branch]),
            Stage.new(key: 'karaoke', label: 'JOYSOUND / DAM', parallel: true, branches: [joysound_branch, dam_branch])
          ]
        )
      end

      def music_post_workflow
        lane_workflow(music_post_branch, 'ミュージックポストの取得、URL紐付け、配信曲登録、期限確認をまとめます。')
      end

      def joysound_workflow
        lane_workflow(joysound_branch, '候補一覧を作り、配信曲登録後にアーティスト読みを補完します。')
      end

      def dam_workflow
        lane_workflow(dam_branch, 'DAM候補一覧を作り、必要ならアーティスト読みを補完してから配信曲へ登録します。')
      end

      def lane_workflow(branch, description)
        Definition.new(
          key: branch.key,
          label: branch.label,
          description:,
          stages: [Stage.new(key: branch.key, label: branch.label, parallel: false, branches: [branch])]
        )
      end

      def music_post_branch
        Branch.new(
          key: 'music_post',
          label: 'うたスキ',
          steps: [
            step(:joysound_music_post, :fetch_music_post, 'ミュージックポストの元データを更新する'),
            step(:joysound_music_post, :fetch_music_post_song_joysound_url, 'ミュージックポストとJOYSOUNDの楽曲URLを紐付ける'),
            step(:display_artist, :fetch_joysound_music_post_artist, '新しいアーティストがあれば登録し、読みを補完する'),
            step(:song, :fetch_joysound_music_post_song, '未登録、または期限切れ・残り30日以内のミュージックポストを配信曲へ登録・更新する'),
            step(:song, :refresh_joysound_music_post_song, '登録済みの配信曲のURLがまだあるか確かめる（なくなった曲は削除する）'),
            step(:song, :update_joysound_music_post_delivery_deadline_dates, 'ミュージックポストの配信期限を配信曲へ反映する')
          ]
        )
      end

      def joysound_branch
        Branch.new(
          key: 'joysound',
          label: 'JOYSOUND',
          steps: [
            step(:joysound_song, :fetch_joysound_touhou_songs, 'JOYSOUNDの東方の候補一覧を更新する'),
            step(:song, :fetch_joysound_songs, '候補一覧から東方の曲を判定して配信曲へ登録する'),
            step(:display_artist, :fetch_joysound_artist, '配信曲の登録で増えたアーティストの読みを補完する')
          ]
        )
      end

      def dam_branch
        Branch.new(
          key: 'dam',
          label: 'DAM',
          steps: [
            step(:dam_song, :fetch_dam_touhou_songs, 'DAM候補一覧とDAMアーティストURLを作る（件数が不自然なら再実行する）'),
            step(:display_artist, :fetch_dam_artist, '新しいアーティストURLがあれば読みを補完する'),
            step(:song, :fetch_dam_songs, 'DAM候補一覧の詳細を配信曲へ登録する')
          ]
        )
      end

      def step(resource_key, operation_key, note)
        Step.new(key: "#{resource_key}:#{operation_key}", resource_key: resource_key.to_s, operation_key: operation_key.to_s, note:)
      end
    end
  end
end
