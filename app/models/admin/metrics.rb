# frozen_string_literal: true

module Admin
  # ホーム・更新画面・メニュー・一覧のチップに出す件数の定義。数え方は一覧のフィルターそのもの（ResourceIndexQuery）で、
  # 押した先の一覧の件数と必ず一致する。キャッシュはせず、表示のたびに数える
  module Metrics
    Metric = Data.define(:key, :label, :unit, :resource_key, :filters) do
      def resource
        ResourceRegistry.fetch(resource_key)
      end

      def count
        query.filtered_count
      end

      # 種別ごとの内訳など。合計は count と一致する
      def count_by(column)
        query.filtered_scope.except(:includes).group(column).count
      end

      def path_options
        { filters: }
      end

      private

      def query
        ResourceIndexQuery.new(
          resource:,
          params: ActionController::Parameters.new(filters:),
          scope: resource.model.all,
          list: resource.list
        )
      end
    end

    DEFINITIONS = [
      Metric.new(key: :original_missing, label: '原曲の紐付け待ち', unit: '曲', resource_key: :song, filters: { original_link: 'missing' }),
      Metric.new(key: :circle_missing, label: 'サークル未設定のアーティスト', unit: '件', resource_key: :display_artist, filters: { circle_setup: 'missing' }),
      Metric.new(key: :orphan_artists, label: '孤立アーティスト', unit: '件', resource_key: :display_artist, filters: { songs: 'blank' }),
      Metric.new(key: :empty_circles, label: '空のサークル', unit: '件', resource_key: :circle, filters: { deletion_candidate: 'only' }),
      Metric.new(key: :unregistered_dam_songs, label: '未登録のDAM候補', unit: '件', resource_key: :dam_song, filters: { song_registration: 'unregistered' }),
      Metric.new(key: :unregistered_music_posts, label: '未登録のミュージックポスト', unit: '件', resource_key: :joysound_music_post, filters: { song_registration: 'unregistered' }),
      # 更新画面のうたスキのレーンに出す配信期限
      Metric.new(key: :expired_music_posts, label: '期限切れ', unit: '件', resource_key: :joysound_music_post, filters: { delivery_deadline_on: 'expired' }),
      Metric.new(key: :music_posts_within_30_days, label: '残り30日以内', unit: '件', resource_key: :joysound_music_post,
                 filters: { delivery_deadline_on: 'within_30_days' }),
      # 使用曲数のグラフの上に出す全体の件数
      Metric.new(key: :touhou_arrange_songs, label: '東方アレンジ', unit: '曲', resource_key: :song, filters: { original_category: 'touhou_arrange' }),
      Metric.new(key: :original_or_other_songs, label: 'オリジナル・その他', unit: '曲', resource_key: :song, filters: { original_category: 'original_or_other' }),
      Metric.new(key: :unused_original_songs, label: '使われていない原曲（重複を除く）', unit: '曲', resource_key: :original_song,
                 filters: { songs: 'blank', is_duplicate: 'false_value' })
    ].index_by(&:key).freeze

    def self.fetch(key)
      DEFINITIONS.fetch(key)
    end

    # 1 リクエストの中で同じ件数を何度も数えないための入れ物（メニューとホームが同じ数字を使う）
    class Counter
      def initialize
        @counts = {}
      end

      def count(key)
        @counts.fetch(key) { @counts[key] = Metrics.fetch(key).count }
      end
    end
  end
end
