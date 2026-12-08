# frozen_string_literal: true

module Scrapers
  class DamSongScraper
    include Retryable

    SEARCH_PAGE_SIZE = 100
    SEARCH_SONG_LIST_SELECTOR = "#anchor-pagetop > main > div.content-wrap > div > div.main-content > div.result-wrap > ul > li"
    ARTIST_SONG_LIST_SELECTOR = "#anchor-pagetop > main > div > div > div.main-content > div.result-wrap > ul > li"
    TITLE_SELECTOR = "#anchor-pagetop > main > div > div > div.main-content > div.song-detail > h2"
    ARTIST_SELECTOR = "#anchor-pagetop > main > div.content-wrap > div > div.main-content > div.song-detail > div.artist-detail"

    def initialize(browser_manager_factory: BrowserManager.method(:new))
      @browser_manager_factory = browser_manager_factory
    end

    # 保存した候補を返す。配信が終わった曲や存在しない曲なら nil を返す
    def fetch_song(song_url)
      raise "Not DAM URL" unless song_url.start_with?(Constants::Karaoke::Dam::SONG_URL)

      browser_manager = browser_manager_factory.call({ timeout: 30 })
      # Chrome が落ちても再試行できるように、起動するところからやり直す
      with_retry(errors: RETRYABLE_ERRORS + [BaseScraper::PageNotReadyError]) do
        browser_manager.with_browser do |browser|
          browser_manager.visit(song_url)
          next if browser_manager.current_url.start_with?(DamScraper::MISSING_PAGE_URL)

          upsert_direct_song(song_url, browser)
        end
      end
    end

    # 検索結果は SEARCH_RESULT_LIMIT 件までしか表示されないので、並び順と語を変えた検索を重ねて全体を覆う
    def fetch_touhou_songs(progress: nil)
      Admin::ProgressReporter.report(progress:, percentage: 2, status: "取得準備中", label: "DAM検索ページへ接続しています...", detail: nil)
      browser_manager = browser_manager_factory.call({ timeout: 30 }, persistent: true)

      browser_manager.with_browser do
        PagedListCollector.new(
          browser_manager:,
          page_size: SEARCH_PAGE_SIZE,
          read_total: self.class.method(:search_total),
          read_items: method(:read_search_songs)
        ).collect(search_lists, progress:) { |item| save_search_song(item) }
      end
    ensure
      browser_manager&.close
    end

    def parse_artist_song_list(display_artist)
      retry_count = 0
      url = display_artist.url + Constants::Karaoke::Dam::OPTION_PATH

      loop do
        with_browser(timeout: 10) do |browser|
          browser.go_to!(url)
          browser.network.wait_idle(interval: 1.0)
          browser.css(ARTIST_SONG_LIST_SELECTOR).each do |element|
            save_artist_song_element(display_artist, element)
          end
        end
        break
      rescue StandardError => e
        retry_count += 1
        log_fetch_retry(resource: :dam_song, url:, error: e, retry_count:)
        break if retry_count > 3
      end
    end

    def self.search_total(text)
      return 0 if text.include?("見つかりませんでした")

      text[/([0-9,]+)\s*件見つかりました/, 1]&.delete(",")&.to_i
    end

    private

    attr_reader :browser_manager_factory

    def with_browser(options, &)
      browser_manager_factory.call(options).with_browser(&)
    end

    def log_fetch_retry(resource:, url:, error:, retry_count:)
      level = retry_count > 3 ? :error : :warn
      action = retry_count > 3 ? :error : :retry
      Admin::OperationLogger.log(level:, event: :external_fetch, action:, resource:, url:, retry_count:, max_retries: 3, error: error.message)
    end

    def upsert_direct_song(song_url, browser)
      song_title = browser.at_css(TITLE_SELECTOR)&.inner_text
      artist_el = browser.at_css(ARTIST_SELECTOR)
      artist_name = artist_el&.inner_text
      raise BaseScraper::PageNotReadyError, "DAMの曲名と歌手名を読み取れません: #{song_url}" if song_title.blank? || artist_name.blank?

      artist_url = URI.join(Constants::Karaoke::Dam::BASE_URL, artist_el.at_css("a").attribute("href")).to_s
      display_artist = DisplayArtist.find_or_initialize_by(karaoke_type: "DAM", url: artist_url) { |artist| artist.name = artist_name }
      dam_song = DamSong.find_or_create_by!(url: song_url) do |song|
        song.title = song_title
        song.display_artist = display_artist
      end
      dam_song.update(title: song_title, display_artist:)
      dam_song
    end

    def search_lists
      dam = Constants::Karaoke::Dam
      searches = [[nil, dam::SORT_BY_KANA], [nil, dam::SORT_BY_POPULARITY], *dam::SEARCH_SPLIT_TERMS.map { |term| [term, dam::SORT_BY_KANA] }]
      searches.map do |term, sort|
        PagedListCollector::List.new(
          label: "DAM検索「#{[dam::SEARCH_KEYWORD, term].compact.join(' ')}」",
          page_url: ->(page) { dam.search_url(term:, sort:, page:) },
          result_limit: dam::SEARCH_RESULT_LIMIT,
          limit_expected: term.nil?
        )
      end
    end

    def read_search_songs(browser)
      browser.css(SEARCH_SONG_LIST_SELECTOR).map do |element|
        artist_el = element.at_css("div.result-item-inner > div.artist-name")
        song_el = element.at_css("div.result-item-inner > div.song-name")
        {
          url: absolute_url(song_el),
          title: song_el.inner_text,
          artist_name: artist_el.inner_text,
          artist_url: absolute_url(artist_el)
        }
      end
    end

    def absolute_url(element)
      URI.join(Constants::Karaoke::Dam::BASE_URL, element.at_css("a").attribute("href").to_s).to_s
    end

    def save_search_song(item)
      DamArtistUrl.find_or_create_by!(url: item.fetch(:artist_url))
      display_artist = DisplayArtist.find_or_initialize_by(karaoke_type: "DAM", url: item.fetch(:artist_url)) { |artist| artist.name = item.fetch(:artist_name) }
      dam_song = DamSong.find_or_initialize_by(url: item.fetch(:url))
      dam_song.update!(title: item.fetch(:title), display_artist:)
    end

    def save_artist_song_element(display_artist, element)
      song_el = element.at_css("div.result-item-inner > div.song-name")
      song_title = song_el.inner_text
      song_url = URI.join(Constants::Karaoke::Dam::BASE_URL, song_el.at_css("a").attribute("href")).to_s
      return if display_artist.name == "田原俊彦" && song_title != "サヨナラはどこか蒼い"

      description = element.at_css("div.result-item-inner > div.description").inner_text
      return unless dam_artist_song_allowed?(display_artist, description)

      dam_song = DamSong.find_or_create_by!(url: song_url) do |song|
        song.title = song_title
        song.display_artist = display_artist
      end
      dam_song.update!(title: song_title, display_artist:)
    end

    def dam_artist_song_allowed?(display_artist, description)
      !(display_artist.url.in?(Constants::Karaoke::Dam::EXCEPTION_URLS) || Constants::Karaoke::Dam::EXCEPTION_WORDS.any? { |word| description.include?(word) }) || description&.include?("東方")
    end
  end
end
