class JoysoundMusicPostFetcher
  MUSIC_POST_PAGE_SIZE = 20
  ARTIST_SONG_PAGE_SIZE = 20
  # 「24件(1-20件目表示)」の総件数
  ARTIST_SONG_TOTAL_PATTERN = /([0-9,]+)件\s*[(（][0-9,]+-[0-9,]+件目表示/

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

    # 1 組の曲一覧を読み切れなくても残りのアーティストを続け、失敗した分は実行記録に残す
    def fetch_music_post_song_joysound_url(progress: nil)
      artist_names = JoysoundMusicPost.where(joysound_url: [nil, ""]).distinct.pluck(:artist)

      DisplayArtist.process_with_progress(
        DisplayArtist.music_post.where(name: artist_names).to_a,
        label: "ミュージックポストのJOYSOUND URL",
        progress:,
        progress_options: { status: "JOYSOUND URL取得中", label: "ミュージックポストのJOYSOUND URLを検索しています" },
        worker_factory: -> { BrowserManager.new({ timeout: 10 }, persistent: true) },
        worker_teardown: ->(browser_manager) { browser_manager.close },
        continue_on_error: true
      ) do |display_artist, browser_manager|
        link_artist_songs(display_artist, browser_manager)
      end
    end

    def progress_percentage(current, total)
      Admin::ProgressReporter.percentage(current, total)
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

    def absolute_joysound_url(path)
      URI.join(Constants::Karaoke::Joysound::BASE_URL, path).to_s
    end

    private

    def link_artist_songs(display_artist, browser_manager)
      list = Scrapers::PagedListCollector::List.new(
        label: "「#{display_artist.name}」の曲一覧",
        page_url: ->(page) { "#{display_artist.url}?sortOrder=new&orderBy=desc&page=#{page}" }
      )
      failure_summary = browser_manager.with_browser do
        Scrapers::PagedListCollector.new(
          browser_manager:,
          page_size: ARTIST_SONG_PAGE_SIZE,
          read_total: method(:artist_song_total),
          read_items: method(:read_artist_songs)
        ).collect([list]) { |item| link_music_post(display_artist, item) }
      end
      return unless failure_summary

      raise(failure_summary[:failures].map { |failure| "#{failure[:record]}: #{failure[:error]}" }.join("、"))
    end

    # 消えたアーティストページには総件数が出ない。紐付ける曲がないだけなので、失敗にせず 0 件とする
    def artist_song_total(text)
      return 0 if Scrapers::JoysoundScraper::MISSING_PAGE_MESSAGES.any? { |message| text.include?(message) }

      text[ARTIST_SONG_TOTAL_PATTERN, 1]&.delete(",")&.to_i
    end

    def read_artist_songs(browser)
      joysound_song_links(browser).map do |link|
        { url: absolute_joysound_url(link.attribute("href").to_s), title: joysound_song_link_title(link) }
      end
    end

    # 再投稿された曲は、同じ歌手・同じ曲名のポストが新旧で並ぶ。紐付け済みのポストを別の曲の URL で上書きしないように、
    # まだ空のポストにだけ付ける。曲一覧は新しい順に読むので、ポストも期限の新しいほうから割り当てる
    def link_music_post(display_artist, item)
      posts = JoysoundMusicPost.where(artist: display_artist.name, title: item.fetch(:title))
      return if posts.exists?(joysound_url: item.fetch(:url))

      posts.where(joysound_url: [nil, ""]).order(delivery_deadline_on: :desc).first&.update!(joysound_url: item.fetch(:url))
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
