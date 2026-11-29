require 'csv'

module Admin
  class KaraokeSongBulkEditor
    COLUMNS = Operations::SongTsvOperation::SONG_EXPORT_COLUMNS
    URL_COLUMNS = %w[
      youtube_url nicovideo_url apple_music_url youtube_music_url spotify_url line_music_url
    ].freeze
    EDITABLE_COLUMNS = ['original_songs', *URL_COLUMNS].freeze

    Result = Data.define(:updated_count, :skipped_count, :errors)
    PreviewResult = Data.define(:checked_count, :errors, :rows)

    def self.normalize_original_song_title(title)
      title.to_s.unicode_normalize(:nfkc)
           .tr('〜∼', '~')
           .gsub(/[[:space:]]+/, ' ')
           .gsub(/\s*~\s*/, ' ~ ')
           .strip
    end

    def self.search_original_song_options(query, limit: 20)
      normalized_query = normalize_original_song_title(query)
      scope = OriginalSong.non_duplicated.includes(:original).order(:title)
      return scope.limit(limit).to_a if normalized_query.blank?

      songs = scope.to_a
      songs = songs.select { |song| original_song_search_match?(song.title, normalized_query) } if normalized_query.present?

      songs.first(limit)
    end

    def self.normalized_original_song_search_key(title)
      normalize_original_song_title(title)
        .downcase
        .gsub(%r{[[:space:]~・･!！?？.,，、/／&＆:：()\[\]（）「」『』【】-]+}, '')
    end

    def self.original_song_search_match?(title, normalized_query)
      normalized_title = normalize_original_song_title(title)
      return true if normalized_title.include?(normalized_query)

      title_key = normalized_original_song_search_key(normalized_title)
      query_key = normalized_original_song_search_key(normalized_query)
      query_key.present? && (title_key.include?(query_key) || query_key.include?(title_key))
    end

    def initialize(actor_name:)
      @actor_name = actor_name
      @song_resource = ResourceRegistry.fetch(:song)
    end

    def update_from_form_rows(row_params)
      update_rows(normalized_form_rows(row_params))
    end

    def update_from_tsv(tsv)
      rows = parse_tsv_rows(tsv)
      return rows if rows.is_a?(Result)

      update_rows(rows)
    rescue CSV::MalformedCSVError => e
      Result.new(updated_count: 0, skipped_count: 0, errors: ["TSVを読み取れませんでした: #{e.message}"])
    end

    def preview_from_form_rows(row_params)
      preview_rows(normalized_form_rows(row_params), include_unchanged: false)
    end

    def preview_from_tsv(tsv)
      rows = parse_tsv_rows(tsv)
      return PreviewResult.new(checked_count: 0, errors: rows.errors, rows: []) if rows.is_a?(Result)

      preview_rows(rows, include_unchanged: true)
    rescue CSV::MalformedCSVError => e
      PreviewResult.new(checked_count: 0, errors: ["TSVを読み取れませんでした: #{e.message}"], rows: [])
    end

    def resolve_original_song_titles(text)
      errors = []
      entries = resolve_original_song_entries(text.to_s, 1, errors, with_candidates: true)
      original_songs = entries.filter_map { |entry| entry.fetch(:original_song) }

      {
        titles: errors.present? ? [] : original_songs.map(&:title),
        items: entries.map { |entry| original_song_resolution_item(entry) },
        errors: errors.map { |error| error.sub(/\A1行目: /, '') }
      }
    end

    def update_original_songs_for(song, text)
      errors = []
      original_songs = resolve_original_songs(text.to_s, 1, errors)
      return Result.new(updated_count: 0, skipped_count: 0, errors: errors.map { |error| error.sub(/\A1行目: /, '') }) if errors.present?

      before_codes = song.original_songs.map(&:code).sort
      before_titles = song.original_songs.map(&:title)
      return Result.new(updated_count: 0, skipped_count: 1, errors: []) if before_codes == original_songs.map(&:code).sort

      original_songs_change = original_songs_change_log_field(changed: true, before_titles:, after_titles: original_songs.map(&:title))

      # 付け替えは代入した時点で中間の表に書くので、履歴と同じトランザクションの中で代入する（履歴が書けなければ付け替えも戻す）
      Song.transaction do
        song.original_songs = original_songs
        song.save!
        ChangeLog.record_update!(resource: song_resource, record: song, actor_name:, extra_changed_fields: original_songs_change)
      end
      Result.new(updated_count: 1, skipped_count: 0, errors: [])
    end

    private

    attr_reader :actor_name, :song_resource

    def normalized_form_rows(row_params)
      row_params.to_h.map do |song_id, attributes|
        attributes.to_h.stringify_keys.slice(*EDITABLE_COLUMNS).merge('id' => song_id)
      end
    end

    def parse_tsv_rows(tsv)
      table = CSV.parse(tsv.to_s, col_sep: "\t", headers: true, converters: nil, liberal_parsing: true)
      missing_columns = KaraokeSongTsvColumns.missing_columns(table.headers, COLUMNS)
      if missing_columns.present?
        missing_labels = KaraokeSongTsvColumns.labels(missing_columns).join(', ')
        return Result.new(updated_count: 0, skipped_count: 0, errors: ["TSVの列が不足しています: #{missing_labels}"])
      end

      table.map { |row| KaraokeSongTsvColumns.normalized_row(row, COLUMNS) }
    end

    def update_rows(rows)
      updates, errors = build_updates(rows)
      return Result.new(updated_count: 0, skipped_count: rows.size, errors:) if errors.present?

      updated_count = 0
      skipped_count = 0

      Song.transaction do
        updates.each do |update|
          if update_applied?(update)
            updated_count += 1
          else
            skipped_count += 1
          end
        end
      end

      Result.new(updated_count:, skipped_count:, errors: [])
    end

    def preview_rows(rows, include_unchanged:)
      updates, errors = build_updates(rows)
      preview_items = updates.filter_map do |update|
        item = preview_item(update)
        item if include_unchanged || item.fetch(:changed)
      end

      PreviewResult.new(checked_count: preview_items.size, errors:, rows: preview_items)
    end

    def build_updates(rows)
      errors = []
      songs_by_id = fetch_songs_by_id(rows)
      updates = KaraokeSongTsvColumns.identified_rows(rows, errors).filter_map do |row, row_number, song_id|
        song = songs_by_id[song_id]
        unless song
          errors << "#{row_number}行目: 楽曲ID #{song_id} が見つかりません。"
          next
        end

        original_songs = resolve_original_songs(row['original_songs'].to_s, row_number, errors)
        {
          song:,
          original_songs:,
          attributes: normalized_url_attributes(row)
        }
      end

      [updates, errors]
    end

    def fetch_songs_by_id(rows)
      ids = rows.filter_map { |row| row['id'].to_s.presence }
      # プレビューの行はアーティスト名も出すので、一緒に読む
      Song.where(id: ids).includes(:display_artist, :original_songs).index_by { |song| song.id.to_s }
    end

    def preview_item(update)
      song = update.fetch(:song)
      attributes = update.fetch(:attributes)
      current_attributes = URL_COLUMNS.index_with { |column| song.public_send(column).to_s }
      original_songs = update.fetch(:original_songs)

      {
        song:,
        original_songs: original_songs.map { |original_song| original_song_preview(original_song) },
        current_original_song_titles: song.original_songs.map(&:title),
        changed_url_columns: URL_COLUMNS.reject { |column| current_attributes[column] == attributes[column].to_s },
        changed: preview_changed?(song, original_songs, current_attributes, attributes)
      }
    end

    def preview_changed?(song, original_songs, current_attributes, attributes)
      song.original_songs.map(&:code).sort != original_songs.map(&:code).sort ||
        URL_COLUMNS.any? { |column| current_attributes[column] != attributes[column].to_s }
    end

    def original_song_preview(original_song)
      {
        code: original_song.code,
        title: original_song.title,
        original_short_title: original_song.original_short_title,
        label: "[#{original_song.original_short_title}] #{original_song.title}"
      }
    end

    def update_applied?(update)
      song = update.fetch(:song)
      before_codes = song.original_songs.map(&:code).sort
      before_titles = song.original_songs.map(&:title)
      song.original_songs = update.fetch(:original_songs)
      song.assign_attributes(update.fetch(:attributes))
      original_songs_changed = before_codes != song.original_songs.map(&:code).sort
      return false unless original_songs_changed || song.changed?

      original_songs_change = original_songs_change_log_field(
        changed: original_songs_changed, before_titles:, after_titles: song.original_songs.map(&:title)
      )

      song.save!
      ChangeLog.record_update!(resource: song_resource, record: song, actor_name:, extra_changed_fields: original_songs_change)
      true
    end

    # `original_songs` is a has_many :through association, so reassigning it never touches Song's
    # own columns and ChangeLog.record_update! would otherwise see a blank `previous_changes` and
    # skip logging. Build the before/after titles explicitly so the link change is still recorded.
    def original_songs_change_log_field(changed:, before_titles:, after_titles:)
      return {} unless changed

      {
        'original_songs' => {
          label: '原曲',
          before: before_titles.join('/').presence,
          after: after_titles.join('/').presence
        }
      }
    end

    # 保存のときと同じ形にそろえてから比べる（確認画面に「list= 付き」のまま出て、保存すると消えている、ということがないように）
    def normalized_url_attributes(row)
      URL_COLUMNS.index_with { |column| Song.normalize_value_for(column, row[column].to_s) }
    end

    def resolve_original_songs(text, row_number, errors)
      resolve_original_song_entries(text, row_number, errors)
        .filter_map { |entry| entry.fetch(:original_song) }
        .uniq(&:code)
    end

    # 見つからない原曲の候補（原曲を全件読んで探す）は、ピッカーに返すときだけ作る。チェックと反映では捨てるだけなので作らない
    def resolve_original_song_entries(text, row_number, errors, with_candidates: false)
      queries = original_song_queries(text)
      return [] if queries.blank?

      queries.map do |query|
        candidates = original_songs_by_normalized_title[normalize_original_song_title(query)]
        if candidates.blank?
          error = "#{row_number}行目: 原曲「#{query}」が見つかりません。"
          errors << error
          next({ query:, original_song: nil, error:, candidates: with_candidates ? candidate_original_songs_for_query(query) : [] })
        end
        if candidates.many?
          error = "#{row_number}行目: 原曲「#{query}」が複数候補に一致しました。"
          errors << error
          next({ query:, original_song: nil, error:, candidates: candidates })
        end

        { query:, original_song: candidates.first, error: nil, candidates: [] }
      end
    end

    def candidate_original_songs_for_query(query)
      self.class.search_original_song_options(query, limit: 6)
    end

    def original_song_resolution_item(entry)
      original_song = entry.fetch(:original_song)

      {
        input_title: entry.fetch(:query),
        title: original_song&.title || entry.fetch(:query),
        exists: original_song.present?,
        error: entry.fetch(:error)&.sub(/\A1行目: /, ''),
        candidates: entry.fetch(:candidates, []).map { |candidate| original_song_preview(candidate) }
      }
    end

    def original_song_queries(text)
      normalized_text = text.to_s.strip.sub(/\A原曲[:：]\s*/, '')
      return [] if normalized_text.blank?

      normalized_text.split(/\r\n|\r|\n/).flat_map do |line|
        line = line.strip
        next [] if line.blank?
        next [line] if known_original_song_title?(line)

        split_original_song_queries(line)
      end
    end

    def split_original_song_queries(text)
      tokens = text.split(%r{([/／,，、&＆])}).compact_blank
      queries = []
      index = 0

      while index < tokens.size
        if original_song_delimiter?(tokens[index])
          index += 1
          next
        end

        best_end = longest_known_title_end(tokens, index)
        if best_end
          queries << tokens[index..best_end].join.strip
          index = best_end + 1
          index += 1 if original_song_delimiter?(tokens[index])
          next
        end

        queries << tokens[index].strip
        index += 1
      end

      queries.compact_blank
    end

    def longest_known_title_end(tokens, start_index)
      best_end = nil
      current = +''

      (start_index...tokens.size).each do |index|
        current << tokens[index]
        best_end = index if known_original_song_title?(current.strip)
      end

      best_end
    end

    def original_song_delimiter?(token)
      return false if token.nil?

      token.match?(%r{\A[/／,，、&＆]\z})
    end

    def known_original_song_title?(title)
      original_songs_by_normalized_title.key?(normalize_original_song_title(title))
    end

    def original_songs_by_normalized_title
      @original_songs_by_normalized_title ||= grouped_original_songs_by_normalized_title
    end

    def grouped_original_songs_by_normalized_title
      OriginalSong
        .non_duplicated
        .includes(:original)
        .order(:code)
        .to_a
        .group_by { |original_song| normalize_original_song_title(original_song.title) }
    end

    def normalize_original_song_title(title)
      self.class.normalize_original_song_title(title)
    end
  end
end
