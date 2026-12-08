# frozen_string_literal: true

module Scrapers
  class JoysoundArtistScraper
    include Retryable

    # アーティスト名（h1）と同じ区画にある「(ヨミ)」。下に続く曲の一覧の文字は含めない
    ARTIST_READING_SELECTOR = "main section:has(h1) p"

    def initialize(
      browser_manager_factory: BrowserManager.method(:new),
      display_artist_resolver: JoysoundDisplayArtistResolver.new
    )
      @browser_manager_factory = browser_manager_factory
      @display_artist_resolver = display_artist_resolver
    end

    # 読めなかったアーティストは失敗として数え、残りを続ける（「変更なし」に紛れさせない）
    def fetch_artist_readings(progress: nil)
      DisplayArtist.process_with_progress(
        DisplayArtist.joysound.name_reading_empty.to_a,
        label: "JOYSOUNDアーティスト読み",
        progress:,
        progress_options: { status: "JOYSOUNDアーティスト取得中", label: "JOYSOUNDアーティスト読みを取得しています" },
        worker_factory: -> { browser_manager_factory.call({ timeout: 30 }, persistent: true) },
        worker_teardown: ->(browser_manager) { browser_manager.close },
        continue_on_error: true
      ) do |display_artist, browser_manager|
        update_artist_reading(display_artist, browser_manager)
      end
    end

    # 1 組の検索に失敗しても残りのアーティストを続け、失敗した分は実行記録に残す
    def register_music_post_artists(progress: nil)
      DisplayArtist.process_with_progress(
        unregistered_music_post_artists,
        label: "ミュージックポストアーティスト",
        progress:,
        progress_options: { status: "ミュージックポストアーティスト取得中", label: "ミュージックポストアーティストを検索しています" },
        worker_factory: -> { browser_manager_factory.call({ timeout: 10, window_size: [1440, 2000] }, persistent: true) },
        worker_teardown: ->(browser_manager) { browser_manager.close },
        continue_on_error: true
      ) do |artist, browser_manager|
        register_music_post_artist(artist, browser_manager)
      end
    end

    def self.progress_percentage(current, total)
      Admin::ProgressReporter.percentage(current, total)
    end

    def self.search_url(artist)
      uri = URI.join(Constants::Karaoke::Joysound::BASE_URL, "search/artist")
      uri.query = URI.encode_www_form(match: 1, keyword: artist)
      uri.to_s
    end

    def self.search_no_data?(browser)
      browser.at_css("body")&.inner_text.to_s.include?("該当データがありません")
    end

    def self.search_result_links(browser)
      browser.css('a[href^="/web/search/artist/"]')
    end

    def self.search_result_name(link)
      link.css("p").map { |node| node.inner_text.to_s.strip }.find(&:present?) ||
        link.inner_text.to_s.gsub(/\A新曲あり/, "").strip
    end

    def self.name_reading(browser, artist)
      reading = browser.css(ARTIST_READING_SELECTOR).map { |node| node.inner_text.to_s.strip }.find do |text|
        text.match?(/\A[（(].+[）)]\z/)
      end
      lines = browser.at_css("body")&.inner_text.to_s.lines.map(&:strip).compact_blank
      artist_index = lines.index(artist)
      reading ||= lines[(artist_index || -1) + 1] if artist_index

      return "" unless reading&.match?(/\A[（(].+[）)]\z/)

      reading.gsub(/[（）()]/, "")
    end

    def self.absolute_joysound_url(path)
      URI.join(Constants::Karaoke::Joysound::BASE_URL, path).to_s
    end

    private

    attr_reader :browser_manager_factory, :display_artist_resolver

    # 開くところから読み取りまでを再試行する。永続ブラウザが落ちたら、残りのアーティストのためにも起動し直す
    def with_page_retry(browser_manager)
      with_retry(
        errors: RETRYABLE_ERRORS + [BaseScraper::PageNotReadyError],
        on_retry: ->(error, _count) { browser_manager.restart if error.is_a?(Ferrum::DeadBrowserError) }
      ) do
        browser_manager.with_browser do |browser|
          # 永続ブラウザは開いたページすべての通信を記録し続けるので、開く前に消す
          browser_manager.clear_network_traffic
          yield browser
        end
      end
    end

    def update_artist_reading(display_artist, browser_manager)
      with_page_retry(browser_manager) do |browser|
        browser_manager.visit(display_artist.url)
        name_reading = self.class.name_reading(browser, display_artist.name)

        if name_reading.present?
          display_artist.update!(name_reading:)
        elsif !missing_page?(browser)
          raise BaseScraper::PageNotReadyError, "JOYSOUNDアーティストの読みを読み取れません: #{display_artist.url}"
        end
      end
    end

    def missing_page?(browser)
      text = browser.at_css("body")&.inner_text.to_s
      JoysoundScraper::MISSING_PAGE_MESSAGES.any? { |message| text.include?(message) }
    end

    def unregistered_music_post_artists
      music_post_artists = JoysoundMusicPost.distinct.pluck(:artist).sort
      completed_artists = DisplayArtist.music_post.where.not(name_reading: [nil, ""]).distinct.pluck(:name).sort
      music_post_artists - completed_artists
    end

    def register_music_post_artist(artist, browser_manager)
      with_page_retry(browser_manager) do |browser|
        browser_manager.visit(self.class.search_url(artist))

        if self.class.search_no_data?(browser)
          remove_missing_music_post_artist(artist)
        else
          upsert_music_post_artist(artist, browser_manager)
        end
      end
    rescue JoysoundDisplayArtistResolver::Conflict => e
      # 同名のアーティストの整理は人が判断するので、取得の失敗には数えない
      Admin::OperationLogger.log(level: :error, event: :db_update, action: :skip, resource: :display_artist, name: artist, error: e.message)
    end

    def remove_missing_music_post_artist(artist)
      JoysoundMusicPost.where(artist:).destroy_all
      DisplayArtist.find_by(name: artist, karaoke_type: "JOYSOUND(うたスキ)")&.destroy
    end

    def upsert_music_post_artist(artist, browser_manager)
      browser = browser_manager.browser
      links = self.class.search_result_links(browser)
      raise BaseScraper::PageNotReadyError, "JOYSOUNDのアーティスト検索の結果を読み取れません: #{artist}" if links.empty?

      artist_link = links.find { |link| self.class.search_result_name(link) == artist }
      return unless artist_link

      browser_manager.visit(self.class.absolute_joysound_url(artist_link.attribute("href").to_s))
      resolution = display_artist_resolver.resolve(
        name: artist,
        karaoke_type: "JOYSOUND(うたスキ)",
        url: browser_manager.current_url
      )
      name_reading = self.class.name_reading(browser, artist)
      # 読みがなくても曲の URL は紐付けられるので、読み直す前に登録しておく
      resolution.artist.update!(name_reading:)
      return if name_reading.present? || missing_page?(browser)

      raise BaseScraper::PageNotReadyError, "うたスキアーティストの読みを読み取れません: #{artist}"
    end
  end
end
