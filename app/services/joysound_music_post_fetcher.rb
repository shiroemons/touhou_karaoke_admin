class JoysoundMusicPostFetcher
  include Retryable

  MUSIC_POST_PAGE_SIZE = 20
  ARTIST_SONG_LIST_OPTION = "?sortOrder=new&orderBy=desc&startIndex=0#songList".freeze

  class << self
    def fetch_music_post(progress: nil)
      browser_manager = BrowserManager.new({ timeout: 30 }, persistent: true)

      browser_manager.with_browser do
        Scrapers::PagedListCollector.new(
          browser_manager:,
          page_size: MUSIC_POST_PAGE_SIZE,
          read_total: ->(text) { text[/検索結果[：:]\s*([0-9,]+)\s*件/, 1]&.delete(",")&.to_i },
          read_items: method(:read_music_posts)
        ).collect(music_post_lists, progress:, status: "ミュージックポスト取得中") { |item| save_music_post(item) }
      end
    ensure
      browser_manager&.close
    end

    def fetch_music_post_song_joysound_url(progress: nil)
      browser = Ferrum::Browser.new(timeout: 10, window_size: [1440, 2000], browser_options: { 'no-sandbox': nil })

      artist_names = JoysoundMusicPost.where(joysound_url: [nil, ""]).distinct.pluck(:artist)
      display_artists = DisplayArtist.music_post.where(name: artist_names)
      total_count = display_artists.count
      reporter = progress_reporter(
        progress:,
        status: "JOYSOUND URL取得中",
        label: "ミュージックポストのJOYSOUND URLを検索しています",
        unit: "アーティスト"
      )
      display_artists.each.with_index(1) do |display_artist, index|
        reporter&.advance(current: index - 1, total: total_count, force: true)
        with_retry(errors: Retryable::STALE_PAGE_ERRORS) { link_artist_songs(browser, display_artist) }
        reporter&.advance(current: index, total: total_count, force: true)
      end
    rescue StandardError => e
      Admin::OperationLogger.log(level: :error, event: :external_fetch, action: :error, resource: :joysound_music_post, error: e.message)
      browser.screenshot(path: "tmp/music_post.png")
    ensure
      browser&.quit
    end

    def progress_percentage(current, total)
      Admin::ProgressReporter.percentage(current, total)
    end

    def progress_reporter(progress:, status:, label:, unit: "件")
      return unless progress

      Admin::ProgressReporter.new(progress:, status:, label:, unit:)
    end

    def joysound_song_links(browser)
      browser.css('#songList [data-testid="card-information"] a[href^="/web/search/song/"]')
    end

    def joysound_song_link_title(link)
      display_title = link.css("h3, p")
                          .map { |node| node.inner_text.to_s.squish }
                          .find(&:present?)
      display_title ||= link.inner_text.to_s.squish

      display_title.split("／").first.to_s.squish
    end

    def joysound_artist_next_song_list_link(browser)
      browser.css('#songList a[href*="page="]').find do |link|
        link.inner_text.to_s.include?("次") || link.attribute("href").to_s.include?("#songList")
      end
    end

    def absolute_joysound_url(path)
      URI.join(Constants::Karaoke::Joysound::BASE_URL, path).to_s
    end

    private

    def link_artist_songs(browser, display_artist)
      browser.go_to!(display_artist.url + ARTIST_SONG_LIST_OPTION)
      sleep(1.0)

      loop do
        joysound_song_links(browser).each do |link|
          title = joysound_song_link_title(link)
          record = JoysoundMusicPost.find_by(artist: display_artist.name, title:)
          next unless record

          record.joysound_url = absolute_joysound_url(link.attribute("href").to_s)
          record.save! if record.changed?
        end

        next_link = joysound_artist_next_song_list_link(browser)
        break unless next_link

        next_link.focus.click
        sleep(1.0)
      end
    end

    def music_post_lists
      {
        "ZUN楽曲のミュージックポスト" => Constants::Karaoke::Joysound::MUSIC_POST_ZUN_URL,
        "あきやまうに楽曲のミュージックポスト" => Constants::Karaoke::Joysound::MUSIC_POST_AKIYAMA_URL
      }.map do |label, url|
        Scrapers::PagedListCollector::List.new(label:, page_url: ->(page) { url.sub("/page:1?", "/page:#{page}?") })
      end
    end

    def read_music_posts(browser)
      browser.css("#box_music_list_bottom > div.music_block").map do |element|
        {
          url: element.at_css("a").property("href"),
          title: element.at_css("div > span.music_name").inner_text.gsub(/[[:space:]]/, " ").gsub("  ", " ").strip,
          artist: element.at_css("div > span.artist_name").inner_text.gsub(/[[:space:]]/, " ").gsub("  ", " ").strip,
          producer: element.at_css("div > span.producer_name").inner_text.gsub("配信ユーザー:", "").squish,
          delivery_deadline_on: Date.parse(element.at_css("div > span.delivery_status").inner_text.gsub("配信期限:", "").squish)
        }
      end
    end

    # 曲名などはサイト側で変わることがあるので、URL で引いて更新する
    def save_music_post(item)
      record = JoysoundMusicPost.find_or_initialize_by(url: item.fetch(:url))
      record.assign_attributes(item)
      record.save! if record.changed?
    end
  end
end
