# frozen_string_literal: true

module Scrapers
  class JoysoundSongScraper
    include Retryable

    PAGE_SIZE = 20
    CARD_SELECTOR = '[data-testid="card-information"]'
    SONG_LINK_SELECTOR = 'a[href^="/web/search/song/"]'
    TITLE_LINK_SELECTOR = 'a[href^="/web/search/title/"]'
    DIRECT_TITLE_SELECTOR = '[data-testid="card-information"] p'
    DIRECT_ARTIST_SELECTOR = 'table tr td a[href^="/web/search/artist/"]'
    SONG_TOTAL_PATTERN = /曲一覧\s*[(（]([0-9,]+)件/
    TITLE_TOTAL_PATTERN = /番組一覧\s*[(（]([0-9,]+)件/

    def initialize(browser_manager_factory: BrowserManager.method(:new))
      @browser_manager_factory = browser_manager_factory
    end

    # 「東方系」ジャンルに入っていない曲（東方LostWord など）は、名前に「東方」を含む番組の曲一覧から拾う。
    # 東方の曲かどうかは、配信曲へ登録するときに作曲者で判定する
    def fetch_touhou_songs(progress: nil)
      Admin::ProgressReporter.report(progress:, percentage: 2, status: "取得準備中", label: "JOYSOUND東方系検索ページへ接続しています...", detail: nil)
      browser_manager = @browser_manager_factory.call({ timeout: 30 }, persistent: true)

      browser_manager.with_browser do
        # 番組の曲一覧には対応サービスの表示がないことがあるので、ジャンルの一覧を先に読んで優先する
        lists = [genre_list, *title_lists(browser_manager, progress:)]
        collector(browser_manager, SONG_TOTAL_PATTERN, :read_songs).collect(lists, progress:) { |item| save_song(item) }
      end
    ensure
      browser_manager&.close
    end

    # 保存した候補を返す。曲のページが存在しなければ nil を返す
    def fetch_song_direct(url:)
      browser_manager = @browser_manager_factory.call({ timeout: 30 })
      display_title = with_retry(errors: RETRYABLE_ERRORS + [BaseScraper::PageNotReadyError]) do
        browser_manager.with_browser do |browser|
          browser_manager.visit(url)
          read_direct_title(browser, url)
        end
      end
      return unless display_title

      # 対応サービスは曲のページからは読まないので、一覧から登録した候補の値を変えない
      save_song({ url:, display_title: })
    end

    def self.display_title(link)
      title = link.at_css("p")&.inner_text&.strip
      artist = link.at_css("div.font-medium")&.inner_text&.strip

      [title, artist].compact_blank.join("／")
    end

    private

    # 一覧から登録した候補と同じ「曲名／歌手名」にそろえる
    def read_direct_title(browser, url)
      names = [DIRECT_TITLE_SELECTOR, DIRECT_ARTIST_SELECTOR].map { |selector| browser.at_css(selector)&.inner_text.to_s.strip }
      return names.join("／") if names.all?(&:present?)

      text = browser.at_css("body")&.inner_text.to_s
      return if JoysoundScraper::MISSING_PAGE_MESSAGES.any? { |message| text.include?(message) }

      raise BaseScraper::PageNotReadyError, "JOYSOUNDの曲名と歌手名を読み取れません: #{url}"
    end

    def collector(browser_manager, total_pattern, reader)
      PagedListCollector.new(
        browser_manager:,
        page_size: PAGE_SIZE,
        read_total: ->(text) { text[total_pattern, 1]&.delete(",")&.to_i },
        read_items: method(reader)
      )
    end

    def genre_list
      PagedListCollector::List.new(
        label: "JOYSOUND東方系ジャンル",
        page_url: ->(page) { "#{Constants::Karaoke::Joysound::TOUHOU_GENRE_URL}&page=#{page}" }
      )
    end

    def title_lists(browser_manager, progress:)
      title_search = PagedListCollector::List.new(
        label: "JOYSOUND番組検索",
        page_url: ->(page) { "#{Constants::Karaoke::Joysound::TOUHOU_TITLE_SEARCH_URL}&page=#{page}" }
      )
      lists = []
      collector(browser_manager, TITLE_TOTAL_PATTERN, :read_titles).collect([title_search], progress:, range: 2..8) do |item|
        lists << PagedListCollector::List.new(label: "JOYSOUND番組「#{item[:name]}」", page_url: ->(page) { "#{item[:url]}?page=#{page}" })
      end
      lists
    end

    def read_titles(browser)
      browser.css("#{CARD_SELECTOR} #{TITLE_LINK_SELECTOR}").map do |link|
        { url: absolute_url(link), name: link.inner_text.squish }
      end
    end

    def read_songs(browser)
      browser.css(CARD_SELECTOR).filter_map do |card|
        link = card.at_css(SONG_LINK_SELECTOR)
        display_title = self.class.display_title(link) if link
        next if display_title.blank?

        tags = card.css("span").map { |tag| tag.inner_text.strip }
        {
          url: absolute_url(link),
          display_title:,
          smartphone_service_enabled: tags.include?("スマホサービス"),
          home_karaoke_enabled: tags.include?("家庭用カラオケ")
        }
      end
    end

    # 表示名はサイト側で変わることがあるので、URL で引いて更新する
    def save_song(item)
      record = JoysoundSong.find_or_initialize_by(url: item.fetch(:url))
      record.assign_attributes(item)
      record.save! if record.changed?
      record
    end

    def absolute_url(link)
      URI.join(Constants::Karaoke::Joysound::BASE_URL, link.attribute("href").to_s).to_s
    end
  end
end
