# frozen_string_literal: true

module Admin
  class WorkflowDefinition
    Step = Data.define(:key, :resource_key, :operation_key, :note, :cadence, :kind, :numbered)
    Branch = Data.define(:key, :label, :steps)
    Stage = Data.define(:key, :label, :parallel, :branches)
    Definition = Data.define(:key, :label, :description, :icon, :stages, :metrics, :deadline_summary) do
      def initialize(deadline_summary: nil, **)
        super
      end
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

      def listed
        definitions.reject { |definition| definition.key == 'full' }
      end

      # レーン（Branch）の表示名。全体更新とレーン単体のフローは同じ Branch を使うので、そこから引く
      def lane_label(lane_key)
        @lane_labels ||= definitions.flat_map(&:stages).flat_map(&:branches).to_h { |branch| [branch.key, branch.label] }.freeze
        @lane_labels.fetch(lane_key.to_s)
      end

      def operation_pair?(resource_key, operation_key)
        operation_pairs.include?([resource_key.to_s, operation_key.to_s])
      end

      def definitions
        [
          full_workflow,
          music_post_workflow,
          joysound_workflow,
          dam_workflow,
          common_workflow
        ]
      end

      private

      def operation_pairs
        [
          music_post_branch,
          joysound_branch,
          dam_branch,
          common_branch
        ].flat_map do |branch|
          branch.steps.map { |step| [step.resource_key, step.operation_key] }
        end.uniq
      end

      def full_workflow
        Definition.new(
          key: 'full',
          label: '全体更新',
          description: 'うたスキを先に処理し、その後JOYSOUNDとDAMを並列実行します。',
          icon: :workflow,
          stages: [
            Stage.new(key: 'music_post', label: 'うたスキ', parallel: false, branches: [music_post_branch]),
            Stage.new(key: 'karaoke', label: 'JOYSOUND / DAM', parallel: true, branches: [joysound_branch, dam_branch])
          ],
          metrics: [],
          # 全体更新はうたスキから処理するので、実行前にうたスキの配信期限を確認できるようにする
          deadline_summary: music_post_deadline_summary(title: 'うたスキの配信期限')
        )
      end

      def music_post_workflow
        Definition.new(
          key: 'music_post',
          label: 'うたスキ',
          description: 'ミュージックポストの取得、URL紐付け、配信曲登録、期限確認をまとめます。',
          icon: :joysound_music_posts,
          stages: [Stage.new(key: 'music_post', label: 'うたスキ', parallel: false, branches: [music_post_branch])],
          metrics: [
            metric('取得済み', -> { JoysoundMusicPost.count }, '件', :admin_joysound_music_posts_path),
            metric('配信曲', -> { Song.music_post.count }, '曲', :admin_songs_path, filters: { karaoke_type: 'joysound_music_post' })
          ],
          deadline_summary: music_post_deadline_summary
        )
      end

      # 集計は画面表示時にだけ行う（進捗の問い合わせなどで定義を読むたびに数えないように、ここでは条件だけ渡す）。
      # hints の kind は、運営者が自分で操作するもの（:action）か、ワークフローが自動で処理するもの（:auto）か。
      def music_post_deadline_summary(title: '配信期限')
        {
          title:,
          model: JoysoundMusicPost,
          column: :delivery_deadline_on,
          route_name: :admin_joysound_music_posts_path,
          hints: {
            'expired' => { kind: :action, badge: '要対応', text: '一覧から「期限切れを削除」' },
            'within_30_days' => { kind: :auto, badge: '自動', text: '手順4で毎回取り直し' }
          }
        }
      end

      def joysound_workflow
        Definition.new(
          key: 'joysound',
          label: 'JOYSOUND',
          description: '候補一覧を作り、配信曲登録後にアーティスト読みを補完します。',
          icon: :joysound_songs,
          stages: [Stage.new(key: 'joysound', label: 'JOYSOUND', parallel: false, branches: [joysound_branch])],
          metrics: [
            metric('JOYSOUND候補一覧', -> { JoysoundSong.count }, '件', :admin_joysound_songs_path),
            metric('配信曲', -> { Song.joysound.count }, '曲', :admin_songs_path, filters: { karaoke_type: 'joysound' }),
            metric('家庭用対応', -> { JoysoundSong.where(home_karaoke_enabled: true).count }, '件', :admin_joysound_songs_path, filters: { service_enabled: 'home_karaoke' })
          ]
        )
      end

      def dam_workflow
        Definition.new(
          key: 'dam',
          label: 'DAM',
          description: 'DAM候補一覧を作り、必要ならアーティスト読みを補完してから配信曲へ登録します。',
          icon: :dam_songs,
          stages: [Stage.new(key: 'dam', label: 'DAM', parallel: false, branches: [dam_branch])],
          metrics: [
            metric('DAM候補一覧', -> { DamSong.count }, '件', :admin_dam_songs_path),
            metric('配信曲', -> { Song.dam.count }, '曲', :admin_songs_path, filters: { karaoke_type: 'dam' }),
            metric('DAMアーティストURL', -> { DamArtistUrl.count }, '件', :admin_dam_artist_urls_path)
          ]
        )
      end

      def common_workflow
        Definition.new(
          key: 'common',
          label: '共通作業',
          description: '原曲紐付け、TSV入出力、アーティスト整理など配信種別をまたぐ作業です。',
          icon: :workflow,
          stages: [Stage.new(key: 'common', label: '共通作業', parallel: false, branches: [common_branch])],
          metrics: [
            metric('原曲未紐付け', -> { Song.missing_original_songs.count }, '曲', :admin_songs_path, filters: { original_link: 'missing' }),
            metric('読みなし', -> { DisplayArtist.where(name_reading: [nil, '']).count }, '件', :admin_display_artists_path, filters: { name_reading: 'blank' }),
            metric('孤立アーティスト', -> { DisplayArtist.where.missing(:songs).count }, '件', :admin_display_artists_path, filters: { songs: 'blank' })
          ]
        )
      end

      def music_post_branch
        Branch.new(
          key: 'music_post',
          label: 'うたスキ',
          steps: [
            step(:joysound_music_post, :fetch_music_post, 'Music Post元データを更新する', cadence: '毎回'),
            step(:joysound_music_post, :fetch_music_post_song_joysound_url, 'Music PostとJOYSOUND楽曲URLを紐付ける', cadence: '毎回'),
            step(:display_artist, :fetch_joysound_music_post_artist, '新規アーティストがある時だけ登録・読み補完する', cadence: '新規追加時', kind: :conditional),
            step(:song, :fetch_joysound_music_post_song, '未登録、または期限切れ・残り30日以内のMusic Postを配信曲へ登録・更新する', cadence: '毎回'),
            step(:song, :refresh_joysound_music_post_song, '登録済み配信曲のURL存在確認。削除を伴うので結果確認前提', cadence: '確認時', kind: :check),
            step(:song, :update_joysound_music_post_delivery_deadline_dates, 'Music Post側の期限を配信曲へ反映する', cadence: '期限更新時', kind: :check),
            step(:joysound_music_post, :perform_full_joysound_music_post_maintenance, '手順4〜6と期限切れ整理をまとめて行う保守用。手順1〜3の代替ではない', cadence: '保守まとめ', kind: :maintenance, numbered: false)
          ]
        )
      end

      def joysound_branch
        Branch.new(
          key: 'joysound',
          label: 'JOYSOUND',
          steps: [
            step(:joysound_song, :fetch_joysound_touhou_songs, 'JOYSOUND東方系の候補一覧を更新する', cadence: '毎回'),
            step(:joysound_song, :fetch_joysound_detail, 'URLを直接指定してJOYSOUND候補を1件追加・更新する', cadence: '任意', kind: :optional, numbered: false),
            step(:song, :fetch_joysound_songs, '候補一覧から東方対象を判定して配信曲へ登録する', cadence: '毎回'),
            step(:display_artist, :fetch_joysound_artist, '配信曲登録で作られた新規アーティストの読みを補完する', cadence: '新規追加時', kind: :conditional)
          ]
        )
      end

      def dam_branch
        Branch.new(
          key: 'dam',
          label: 'DAM',
          steps: [
            step(:dam_song, :fetch_dam_touhou_songs, 'DAM候補一覧とDAMアーティストURLを作る。通常1回、件数が不自然なら再実行', cadence: '毎回'),
            step(:dam_song, :fetch_dam_song, 'URLを直接指定してDAM候補を1件追加・更新する', cadence: '任意', kind: :optional, numbered: false),
            step(:display_artist, :fetch_dam_artist, '新規アーティストURLがある時だけ読みを補完する', cadence: '新規追加時', kind: :conditional),
            step(:song, :fetch_dam_songs, 'DAM候補一覧の詳細を配信曲へ登録する', cadence: '毎回'),
            step(:song, :update_dam_delivery_models, '新しいDAM配信機種が増えた時だけ再同期する', cadence: '低頻度', kind: :maintenance, numbered: false)
          ]
        )
      end

      def common_branch
        Branch.new(
          key: 'common',
          label: '共通作業',
          steps: [
            step(:song, :export_missing_original_songs, '配信曲登録後に原曲未設定だけを抽出する', numbered: false),
            step(:song, :import_songs_with_original_songs, '編集済みTSVで原曲紐付けと配信URLを反映する', kind: :conditional, numbered: false),
            step(:song, :export_songs, '確認・外部反映用に現在の楽曲TSVを出力する', kind: :conditional, numbered: false),
            step(:display_artist, :validate_display_artist_urls, '削除前に無効URLを確認する', kind: :check, numbered: false),
            step(:display_artist, :cleanup_orphan_display_artists, '楽曲に紐づかないアーティストを整理する', kind: :maintenance, numbered: false)
          ]
        )
      end

      def step(resource_key, operation_key, note, **options)
        Step.new(
          key: "#{resource_key}:#{operation_key}",
          resource_key: resource_key.to_s,
          operation_key: operation_key.to_s,
          note:,
          cadence: options.fetch(:cadence, '必要時'),
          kind: options.fetch(:kind, :main).to_s,
          numbered: options.fetch(:numbered, true)
        )
      end

      # 件数は数えずに数え方（count）だけ持つ。定義は進捗のポーリングでも組み立てるため、
      # ここで COUNT すると問い合わせのたびに全指標を数えてしまう。数えるのは画面表示時だけ。
      def metric(label, count, unit, route_name, **route_options)
        { label:, count:, unit:, route_name:, route_options: }
      end
    end
  end
end
