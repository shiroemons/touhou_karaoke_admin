# frozen_string_literal: true

# JOYSOUND の曲・アーティストのページを読み、外部リンクのプレビューに出す文字だけを抜き出す。
# JOYSOUND は iframe での表示を断っているので、サーバーが読む。読む先は固定のホストと数字の ID だけで、URL は受け取らない。
# 画面の待ち時間になるので、再試行もリダイレクトの追跡もせず、遅い・大きいページはあきらめる（ページを確かめたいときは、リンクを開けばよい）。
# 結果は残さない（配信が終わったあとも「ある」と出し続けないように）
class JoysoundPagePreview
  HOST = 'www.joysound.com'
  OPEN_TIMEOUT = 2 # seconds
  READ_TIMEOUT = 3 # seconds
  # 本文が少しずつ届き続けるときの上限。届いたときにだけ確かめるので、接続や応答の待ちと合わせると、最長で 10 秒ほどになる
  TOTAL_TIMEOUT = 5 # seconds
  # ふつうのページは 350KB ほど
  MAX_BYTES = 1.megabyte
  SONG_ROWS = %w[歌手名 作詞 作曲 関連情報].freeze

  class FetchError < StandardError; end

  # state は :found・:missing（ページがない）・:failed。rows は [見出し, 値] の並び
  Result = Data.define(:state, :title, :reading, :rows) do
    def found?
      state == :found
    end
  end

  class << self
    # kind は song か artist、id は数字だけ（ルートの制約で確かめている）
    def fetch(kind, id)
      path = "/web/search/#{kind}/#{id}"
      status, body = fetch_page(path)
      return empty(:missing) if status == 404
      raise FetchError, "HTTP #{status}" unless status == 200

      document = Nokogiri::HTML(body, nil, 'UTF-8')
      title = text(document.at_css(selectors.dig('page_heading', 'title')))
      raise FetchError, '見出しが見つかりません' if title.blank?

      kind == 'song' ? song(title, document) : artist(title, document)
    rescue FetchError, IOError, SystemCallError, SocketError, Timeout::Error, OpenSSL::SSL::SSLError, Net::ProtocolError, Net::HTTPBadResponse, Zlib::Error => e
      Admin::OperationLogger.log(level: :warn, event: :external_fetch, action: :error, resource: :joysound_preview, path:, error: e.message)
      empty(:failed)
    end

    private

    # 通信はここだけ。[ステータス, 本文] を返す（200 の HTML のほかは、本文を読まない）
    def fetch_page(path)
      deadline = monotonic_now + TOTAL_TIMEOUT
      Net::HTTP.start(HOST, Net::HTTP.https_default_port, use_ssl: true, max_retries: 0,
                                                          open_timeout: OPEN_TIMEOUT, ssl_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) do |http|
        # 途中で return すると、残りの本文を読まずに接続を閉じる
        http.request_get(path) do |response|
          status = response.code.to_i
          return [status, nil] unless status == 200
          raise FetchError, "HTML ではありません（#{response.content_type}）" unless response.content_type == 'text/html'

          return [status, read_limited(response, deadline)]
        end
      end
    end

    def read_limited(response, deadline)
      body = +''
      response.read_body do |chunk|
        body << chunk
        raise FetchError, 'ページが大きすぎます' if body.bytesize > MAX_BYTES
        raise FetchError, '時間切れ' if monotonic_now > deadline
      end
      body
    end

    def song(title, document)
      info = document.css(selectors.dig('song_detail', 'information_rows')).to_h { |row| [text(row.at_css('th')), text(row.at_css('td'))] }
      # 1 つのページに、本人映像などの別の曲番号が並ぶことがある
      numbers = document.css(selectors.dig('song_detail', 'songs')).filter_map { |card| text(card)[/曲番号:\s*(\d+)/, 1] }.uniq
      rows = info.slice(*SONG_ROWS).merge('曲番号' => numbers.join('・')).compact_blank.to_a

      Result.new(state: :found, title:, reading: nil, rows:)
    end

    # 読みは「(イオシストロミ)」の形
    def artist(title, document)
      reading = text(document.at_css(selectors.dig('page_heading', 'artist_reading')))
      Result.new(state: :found, title:, reading: reading.delete_prefix('(').delete_suffix(')').presence, rows: [])
    end

    def empty(state)
      Result.new(state:, title: nil, reading: nil, rows: [])
    end

    def text(node)
      node ? node.text.squish : ''
    end

    def selectors
      @selectors ||= YAML.load_file(Rails.root.join('config/selectors/joysound.yml')).fetch('selectors')
    end

    def monotonic_now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
