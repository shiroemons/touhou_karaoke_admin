# frozen_string_literal: true

module Admin
  class SongReconciliation
    class InvalidSelection < StandardError; end
    class Conflict < StandardError; end

    Change = Data.define(:entry, :codes, :urls) do
      def added = codes - entry.codes
      def removed = entry.codes - codes
      def changed? = added.any? || removed.any? || urls.any?
    end

    attr_reader :pair, :originals, :changes, :selection

    def self.selectable?(original)
      original && !original.is_duplicate && Song::ORIGINAL_OR_OTHER_TITLES.exclude?(original.title)
    end

    def self.catalog(codes, lock: false)
      scope = OriginalSong.where(code: codes.uniq).order(:code)
      if lock
        scope = scope.lock.load
        Original.where(code: scope.map(&:original_code)).order(:code).lock.load
      end
      scope.preload(:original).index_by(&:code)
    end

    def initialize(pair, lock: false, catalog: nil)
      raise Conflict unless pair

      @pair = pair
      @lock = lock
      @catalog = catalog
      @originals = read_originals(pair.codes)
    end

    def eligible?
      pair.codes.all? { |code| self.class.selectable?(originals[code]) }
    end

    def url_copies = @url_copies ||= pair.url_copies
    def available_urls = @available_urls ||= url_copies.transform_values(&:url)

    def skipped_urls(requested)
      return {} unless pair.target

      (requested - available_urls.keys).group_by do |column|
        if pair.target.song.public_send(column).present?
          '設定済みのため維持'
        elsif pair.source.song.public_send(column).blank?
          'コピー元が空欄'
        else
          '形式を確認できないため対象外'
        end
      end
    end

    def select!(mode:, codes:, columns:)
      raise Conflict unless eligible?
      raise InvalidSelection unless string_array?(codes) && string_array?(columns)
      raise InvalidSelection unless (columns - available_urls.keys).empty?

      if pair.urls_only?
        raise InvalidSelection unless mode == 'urls' && codes.empty? && columns.any?

        # 確認時と保存時で送信順が違っても、署名に使う変更内容はサービスの表示順に揃える。
        @selection = { mode:, codes: [], columns: available_urls.keys & columns }
        selected_urls = available_urls.slice(*selection.fetch(:columns))
        @changes = pair.entries.filter_map do |entry|
          urls = selected_urls.select { |column, _| url_copies.fetch(column).target == entry }
          Change.new(entry:, codes: entry.codes, urls:) if urls.any?
        end
        return self
      end

      final = selected_codes(mode, codes).uniq.sort
      raise InvalidSelection if final.empty?

      originals.merge!(read_originals(final - pair.codes))
      raise InvalidSelection unless final.all? { |code| self.class.selectable?(originals[code]) }

      @selection = { mode:, codes: final, columns: columns.uniq.sort }
      targets = pair.target ? [pair.target] : pair.entries
      urls = available_urls.slice(*selection.fetch(:columns))
      @changes = targets.map { |entry| Change.new(entry:, codes: final, urls:) }.select(&:changed?)
      self
    end

    def removes?
      changes.any? { |change| change.removed.any? }
    end

    # 中間表は配信曲の更新日時に現れない。画面の判断材料と、実際に保存する内容を両方照合する。
    def fingerprint
      rows = pair.entries.map do |entry|
        song = entry.song
        [song.id, song.karaoke_type, song.title, song.song_number, song.url, song.display_artist_id, song.display_artist.name,
         entry.circles.map { |circle| [circle.id, circle.name] }, entry.codes, Song::SERVICE_URL_COLUMNS.map { |column| song.public_send(column) }]
      end
      master = originals.values.sort_by(&:code).map { |os| [os.code, os.title, os.original_code, os.original&.title, os.is_duplicate] }
      updates = changes&.map { |change| [change.entry.song.id, change.codes, change.urls] }
      Digest::SHA256.hexdigest([pair.confidence, pair.reason, rows, master, updates].to_json)
    end

    # 呼び出し側で両曲をロックし、署名済みの差分を再確認したトランザクション内で保存する。
    def save!(actor_name:, operation_id: SecureRandom.uuid)
      changes.each do |change|
        song = change.entry.song
        song.original_songs = originals.values_at(*change.codes) unless pair.urls_only?
        song.assign_attributes(change.urls)
        # 原曲だけの変更も直近の更新を対象にする検索用JSONに含める。
        song.updated_at = Time.current
        song.save!
        ChangeLog.record_update!(resource: ResourceRegistry.fetch(:song), record: song, actor_name:,
                                 extra_changed_fields: log_fields(change, operation_id))
      end
    end

    private

    def read_originals(codes)
      return @catalog.slice(*codes) if @catalog

      self.class.catalog(codes, lock: @lock)
    end

    def string_array?(values)
      values.is_a?(Array) && values.all?(String)
    end

    def selected_codes(mode, codes)
      if pair.target
        raise InvalidSelection unless mode == 'copy' && (codes - pair.source.codes).empty?

        return codes
      end

      case mode
      when 'dam' then pair.dam.codes
      when 'joy' then pair.joy.codes
      when 'custom' then codes
      else raise InvalidSelection
      end
    end

    def log_fields(change, operation_id)
      other = (pair.entries - [change.entry]).first.song
      action = { 'copy' => '原曲補完', 'urls' => 'URL補完', 'dam' => 'DAMに統一', 'joy' => 'JOYSOUNDに統一', 'custom' => '原曲を選び直して統一' }.fetch(selection[:mode])
      fields = { 'reconciliation' => { label: action, before: nil, after: "照合相手 #{other.karaoke_type} #{other.title}（#{other.id}） / 操作 #{operation_id}" } }
      fields['original_songs'] = { label: '原曲', before: titles(change.entry.codes), after: titles(change.codes) } unless pair.urls_only?
      fields
    end

    def titles(codes)
      codes.map { |code| "#{originals.fetch(code).title}（#{code}）" }.join(' / ').presence
    end
  end
end
