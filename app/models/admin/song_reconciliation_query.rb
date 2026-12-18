# frozen_string_literal: true

module Admin
  class SongReconciliationQuery
    Entry = Data.define(:song, :circles, :codes, :matcher)
    UrlCopy = Data.define(:target, :url)
    Pair = Data.define(:dam, :joy, :confidence, :reason) do
      def reference? = confidence == 'reference'
      def entries = [dam, joy]
      def ids = { dam_id: dam.song.id, joy_id: joy.song.id }
      def target = entries.find { |entry| entry.codes.empty? }
      def source = entries.find { |entry| entry.codes.any? }
      def common = dam.codes & joy.codes
      def codes = dam.codes | joy.codes
      def urls_only? = dam.codes == joy.codes
      def copy? = target.present? || urls_only?

      def kind
        return 'urls' if urls_only?

        target ? 'missing' : 'different'
      end

      # 原曲が一致した組ではサービスごとに方向が異なる。両方に値のある欄は候補にしない。
      def url_copies
        return {} unless copy?

        Song::SERVICE_URL_COLUMNS.each_with_object({}) do |column, copies|
          destination = target || entries.find { |entry| entry.song.public_send(column).blank? }
          next unless destination && destination.song.public_send(column).blank?

          other = destination == dam ? joy : dam
          raw = other.song.public_send(column)
          next if raw.blank?

          url = Song.normalize_value_for(column, raw)
          next unless LinkPreview.for(url)&.service.to_s == column.to_s.delete_suffix('_url')

          copies[column.to_s] = UrlCopy.new(target: destination, url:)
        end
      end

      def matches?(query)
        terms = query.unicode_normalize(:nfkc).downcase.split(/[[:space:]]+/)
        values = dam.circles.map(&:name) + entries.flat_map { |e| [e.song.title, e.song.song_number, e.song.display_artist.name] }
        text = values.join(' ').unicode_normalize(:nfkc).downcase
        terms.all? { |term| text.include?(term) }
      end
    end

    def initialize(scope)
      @scope = scope.where(karaoke_type: %w[DAM JOYSOUND])
    end

    # 行ごとに相手を引かず、画面にあるアーティストと同じサークルに属する曲をまとめて読む。
    def for_songs(songs)
      ids = songs.map(&:id)
      return [] if ids.empty?

      circles = DisplayArtistsCircle.where(display_artist_id: songs.map(&:display_artist_id)).select(:circle_id)
      artists = DisplayArtistsCircle.where(circle_id: circles).select(:display_artist_id)
      pairs(@scope.where(display_artist_id: artists)).select { |pair| pair.ids.values.intersect?(ids) }
    end

    def pairs(scope = @scope)
      songs = scope.select(:id, :karaoke_type, :title, :song_number, :url, :display_artist_id, :created_at, *Song::SERVICE_URL_COLUMNS)
      excluded = SongReconciliationExclusion.pluck(:dam_id, :joy_id).to_set
      groups = entries(songs).group_by { |entry| [entry.circles.map(&:id), entry.matcher.key] }
      groups.values.flat_map do |group|
        dam, joy = group.partition { |entry| entry.song.karaoke_type == 'DAM' }
        dam.product(joy).filter_map do |left, right|
          pair_for(left, right) unless excluded.include?([left.song.id, right.song.id])
        end
      end
    end

    def find(dam_id, joy_id, lock: false)
      find_many([[dam_id, joy_id]], lock:)[[dam_id, joy_id]]
    end

    # 一括操作の選択順によらず、単曲の保存とも同じ順番でロックする。
    def find_many(keys, lock: false)
      records = @scope.where(id: keys.flatten.uniq).order(:id)
      if lock
        records = records.lock.load
        artists = records.map(&:display_artist_id)
        DisplayArtist.where(id: artists).order(:id).lock.load
        links = DisplayArtistsCircle.where(display_artist_id: artists).order(:id).lock.load
        Circle.where(id: links.map(&:circle_id)).order(:id).lock.load
        SongsOriginalSong.where(song_id: records.map(&:id)).order(:id).lock.load
        records = @scope.where(id: records.map(&:id)).preload(:original_songs)
      end
      by_id = entries(records).index_by { |entry| entry.song.id }
      excluded = SongReconciliationExclusion.where(dam_id: keys.map(&:first)).pluck(:dam_id, :joy_id).to_set
      keys.index_with do |dam_id, joy_id|
        next if excluded.include?([dam_id, joy_id])

        dam = by_id[dam_id]
        joy = by_id[joy_id]
        next unless dam&.song&.karaoke_type == 'DAM' && joy&.song&.karaoke_type == 'JOYSOUND'
        next unless dam.circles == joy.circles

        pair_for(dam, joy)
      end.compact
    end

    private

    def entries(scope)
      songs = scope.preload(display_artist: :circles).to_a
      # 原曲マスタから消えたコードも残す。壊れた紐付けを「未設定」として上書きしない。
      codes = SongsOriginalSong.where(song_id: songs.map(&:id)).order(:original_song_code)
                               .pluck(:song_id, :original_song_code).group_by(&:first)
      songs.filter_map do |song|
        circles = song.display_artist.circles.sort_by(&:id)
        next if circles.empty?

        Entry.new(song:, circles:, codes: codes.fetch(song.id, []).map(&:last), matcher: SongTitleMatcher.new(song))
      end
    end

    def pair_for(dam, joy)
      return if dam.codes.empty? && joy.codes.empty?

      match = dam.matcher.match(joy.matcher, same_originals: dam.codes == joy.codes)
      return unless match

      pair = Pair.new(dam:, joy:, confidence: match.confidence, reason: match.reason)
      pair unless pair.urls_only? && pair.url_copies.empty?
    end
  end
end
