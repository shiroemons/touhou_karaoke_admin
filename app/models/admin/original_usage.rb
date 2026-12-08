# frozen_string_literal: true

module Admin
  # 原作と原曲が、配信曲にどれだけ使われているか（使用曲数のグラフ）。件数は 1 件ずつ数えず、配信曲の一覧の絞り込み
  # （original_code・original_song_code）と同じ結合でまとめて数える。押した先の一覧の件数と必ず一致させる
  class OriginalUsage
    TOP_SONGS_LIMIT = 50
    # マス目の濃さの区切り（1 以上・5 以上・…）。使用曲数は少数の原曲に偏るので、等間隔に分けるとほとんどが同じ濃さになる
    LEVELS = [1, 5, 10, 20, 50].freeze
    # 全体の件数。東方アレンジ・オリジナルその他・紐付け待ちの 3 つで、配信曲をもれなく分ける
    TOTALS = %i[touhou_arrange_songs original_or_other_songs original_missing unused_original_songs].freeze

    Song = Data.define(:record, :original, :count) do
      def used?
        count.positive?
      end

      def level
        LEVELS.count { |from| from <= count }
      end
    end

    # songs は曲番順。omitted_count は省いた原曲の数
    Work = Data.define(:record, :count, :songs, :omitted_count) do
      def used?
        count.positive?
      end

      def duplicates_only?
        songs.empty? && omitted_count.positive?
      end
    end

    Group = Data.define(:label, :works) do
      # 続き物（幺樂団の歴史・東方三月精など）は短縮名が同じで、巻数は正式な名前にしかない
      def name(work)
        short_title = work.record.short_title
        works.many? { |other| other.record.short_title == short_title } ? work.record.title : short_title
      end
    end

    # order は :ranked（使用曲数の多い順）か :original（原作・原曲の一覧と同じ順）
    def initialize(order: :ranked)
      @order = order
    end

    # 同じ曲数のものは、元の順のまま並べる
    def arrange(items)
      return items if order == :original

      ranked(items)
    end

    # 種別ごとの原作。種別の並びは原作の一覧と同じ
    def groups
      works.group_by { |work| work.record.original_type }
           .map { |type, members| Group.new(label: Resources::OriginalList.type_label(type), works: arrange(members)) }
    end

    def top_songs
      @top_songs ||= ranked(songs.select(&:used?)).first(TOP_SONGS_LIMIT)
    end

    # 「オリジナル」「その他」。特定の原曲を指さず、ほかの原曲と比べても意味がないので、順位から分ける。
    # 項目だけを抜くと、原作の曲数が押した先の件数と合わなくなるので、原作ごと分ける
    def unspecified_songs
      @unspecified_songs ||= ranked(partitioned_works.last.flat_map(&:songs).select(&:used?))
    end

    # 棒の長さの基準（画面の中でいちばん多い曲数）
    def largest_work
      @largest_work ||= works.map(&:count).max.to_i
    end

    def largest_song
      @largest_song ||= songs.map(&:count).max.to_i
    end

    def empty?
      largest_work.zero?
    end

    private

    attr_reader :order

    def ranked(items)
      items.sort_by.with_index { |item, index| [-item.count, index] }
    end

    def works
      partitioned_works.first
    end

    def songs
      works.flat_map(&:songs)
    end

    def partitioned_works
      @partitioned_works ||= all_works.partition { |work| work.songs.none? { |song| song.record.title.in?(::Song::ORIGINAL_OR_OTHER_TITLES) } }
    end

    def all_works
      records = OriginalSong.order(:track_number, :code).group_by(&:original_code)
      Original.order(ResourceRegistry.fetch(:original).order, :code).map { |original| build_work(original, records.fetch(original.code, [])) }
    end

    # 重複の印の付いた原曲は、使われていなければ省く（使われていれば原作の曲数に入るので、残す）
    def build_work(original, records)
      songs = records.map { |record| Song.new(record:, original:, count: song_counts.fetch(record.code, 0)) }
      shown, omitted = songs.partition { |song| song.used? || !song.record.is_duplicate }

      Work.new(record: original, count: work_counts.fetch(original.code, 0), songs: shown, omitted_count: omitted.size)
    end

    def song_counts
      @song_counts ||= SongsOriginalSong.group(:original_song_code).count
    end

    # 同じ原作の原曲を 2 つ使う配信曲も、その原作では 1 曲と数える
    def work_counts
      @work_counts ||= SongsOriginalSong.joins(:original_song).group('original_songs.original_code').distinct.count(:song_id)
    end
  end
end
