# frozen_string_literal: true

module Admin
  module KaraokeSongTsvColumns
    LABELS = {
      'id' => '楽曲ID',
      'karaoke_type' => 'カラオケ種別',
      'display_artist_name' => 'アーティスト名',
      'title' => 'タイトル',
      'original_songs' => '原曲',
      'youtube_url' => 'YouTube URL',
      'nicovideo_url' => 'ニコニコ動画 URL',
      'apple_music_url' => 'Apple Music URL',
      'youtube_music_url' => 'YouTube Music URL',
      'spotify_url' => 'Spotify URL',
      'line_music_url' => 'LINE MUSIC URL'
    }.freeze
    KEYS_BY_LABEL = LABELS.invert.freeze

    module_function

    def label(column)
      LABELS.fetch(column.to_s, column.to_s.humanize)
    end

    def labels(columns)
      columns.map { |column| label(column) }
    end

    def key(header)
      header_text = header.to_s
      return header_text if LABELS.key?(header_text)

      KEYS_BY_LABEL[header_text]
    end

    def missing_columns(headers, required_columns)
      normalized_headers = headers.compact.filter_map { |header| key(header) }
      required_columns - normalized_headers
    end

    # 行を楽曲 ID で拾い、[行, 行番号（見出しの次が 2）, 楽曲ID] にする。値のある行で ID が空のものと、前の行と同じ ID のものは
    # 「N行目: …」のエラーにして拾わない（黙って飛ばしたり、同じ曲を 2 回書いて後の行が勝ち、履歴が 2 件になったりしないように）。
    # 値のまったくない行（貼り付けの最後の改行など）は黙って飛ばす
    def identified_rows(rows, errors)
      first_row_numbers = {}
      rows.each.with_index(2).filter_map do |row, row_number|
        song_id = row['id'].to_s
        if song_id.blank?
          errors << "#{row_number}行目: 楽曲IDがありません。" if row.values.any?(&:present?)
          next
        end
        if first_row_numbers.key?(song_id)
          errors << "#{row_number}行目: 楽曲ID #{song_id} が#{first_row_numbers[song_id]}行目と重なっています。"
          next
        end

        first_row_numbers[song_id] = row_number
        [row, row_number, song_id]
      end
    end

    def normalized_row(row, required_columns)
      headers_by_key = row.headers.compact.index_by { |header| key(header) }
      required_columns.index_with do |column|
        header = headers_by_key[column]
        header ? row[header] : nil
      end
    end
  end
end
