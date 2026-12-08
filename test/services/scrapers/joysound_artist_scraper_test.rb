# frozen_string_literal: true

require 'test_helper'
require 'support/html_browser_manager'

module Scrapers
  class JoysoundArtistScraperTest < ActiveSupport::TestCase
    EMPTY_PAGE = '<main></main>'
    NO_DATA_PAGE = '<main>「該当データがありません」</main>'

    setup do
      @artist = create_display_artist(karaoke_type: 'JOYSOUND', name: '魂音泉', name_reading: '', url: 'https://example.com/artist/1')
    end

    test 'fills the reading shown next to the artist name' do
      manager, reports = fetch_readings(@artist.url => artist_page('魂音泉', '(タマオンセン)'))

      assert_equal 'タマオンセン', @artist.reload.name_reading
      assert(reports.none? { |report| report.key?(:failure_summary) })
      assert manager.closed
    end

    test 'reopens a page that was not rendered yet' do
      manager, = fetch_readings(@artist.url => [EMPTY_PAGE, artist_page('魂音泉', '(タマオンセン)')])

      assert_equal 'タマオンセン', @artist.reload.name_reading
      assert_equal 2, manager.visits.size
    end

    test 'reports an artist whose reading cannot be read and continues with the rest' do
      other = create_display_artist(karaoke_type: 'JOYSOUND', name: '森羅万象', name_reading: '', url: 'https://example.com/artist/2')

      manager, reports = fetch_readings(@artist.url => artist_page('魂音泉', nil), other.url => artist_page('森羅万象', '(シンラバンショウ)'))

      assert_equal '', @artist.reload.name_reading, '曲名のかっこ書きを読みとして登録しないこと'
      assert_equal 'シンラバンショウ', DisplayArtist.find(other.id).name_reading
      summary = reports.last[:failure_summary]
      assert_equal 1, summary[:failed_count]
      assert_equal @artist.id, summary[:failures].sole[:record]
      assert manager.closed
    end

    test 'skips a removed artist page without an error' do
      manager, reports = fetch_readings(@artist.url => '<main>このページは見つかりませんでした</main>')

      assert_equal '', @artist.reload.name_reading
      assert_equal [@artist.url], manager.visits
      assert(reports.none? { |report| report.key?(:failure_summary) })
    end

    test 'registers the music post artist whose name matches exactly and removes the one the site does not have' do
      create_music_posts('完全一致', '該当なし')
      artist_url = 'https://www.joysound.com/web/search/artist/357046'

      manager, reports = register_artists(
        search_url('完全一致') => search_page('別の完全一致' => 999_999, '完全一致' => 357_046),
        artist_url => artist_page('完全一致', '(カンゼンイッチ)'),
        search_url('該当なし') => NO_DATA_PAGE
      )

      assert_equal [['完全一致', artist_url, 'カンゼンイッチ']], DisplayArtist.music_post.pluck(:name, :url, :name_reading)
      assert_equal ['完全一致'], JoysoundMusicPost.pluck(:artist)
      assert(reports.none? { |report| report.key?(:failure_summary) })
      assert manager.closed
    end

    test 'searches a music post artist again when the page navigates while being read' do
      create_music_posts('該当なし')

      manager, = register_artists(search_url('該当なし') => NO_DATA_PAGE) { |browser| navigate_during_first_read(browser, :at_css) }

      assert_equal [search_url('該当なし')] * 2, manager.visits
      assert_empty JoysoundMusicPost.all
    end

    test 'registers the remaining music post artists after one search keeps timing out' do
      create_music_posts('時間切れ', '残り')
      artist_url = 'https://www.joysound.com/web/search/artist/1'

      manager, reports = register_artists(
        search_url('時間切れ') => Ferrum::NavigationTimeoutError.new(search_url('時間切れ')),
        search_url('残り') => search_page('残り' => 1),
        artist_url => artist_page('残り', '(ノコリ)')
      )

      assert_equal [%w[残り ノコリ]], DisplayArtist.music_post.pluck(:name, :name_reading)
      assert_equal %w[残り 時間切れ].sort, JoysoundMusicPost.pluck(:artist).sort, '検索できなかったアーティストの曲を消さないこと'
      summary = reports.last[:failure_summary]
      assert_equal 1, summary[:failed_count]
      assert_includes summary[:failures].sole[:record], '時間切れ'
      assert manager.closed
    end

    test 'reports a music post artist whose search result never appears' do
      create_music_posts('描画前')

      manager, reports = register_artists(search_url('描画前') => EMPTY_PAGE)

      assert_equal 4, manager.visits.size
      assert_equal 1, reports.last[:failure_summary][:failed_count]
      assert JoysoundMusicPost.exists?(artist: '描画前')
    end

    test 'reads the music post artist page again when the reading is not shown yet' do
      create_music_posts('描画待ち')
      artist_url = 'https://www.joysound.com/web/search/artist/1'

      _manager, reports = register_artists(
        search_url('描画待ち') => search_page('描画待ち' => 1),
        artist_url => [EMPTY_PAGE, artist_page('描画待ち', '(ビョウガマチ)')]
      )

      assert_equal [%w[描画待ち ビョウガマチ]], DisplayArtist.music_post.pluck(:name, :name_reading)
      assert(reports.none? { |report| report.key?(:failure_summary) })
    end

    test 'registers a music post artist without a reading and reports that the reading is missing' do
      create_music_posts('読みなし')
      artist_url = 'https://www.joysound.com/web/search/artist/1'

      _manager, reports = register_artists(search_url('読みなし') => search_page('読みなし' => 1), artist_url => artist_page('読みなし', nil))

      assert_equal [['読みなし', artist_url, '']], DisplayArtist.music_post.pluck(:name, :url, :name_reading)
      summary = reports.last[:failure_summary]
      assert_equal 1, summary[:failed_count]
      assert_equal 'うたスキアーティストの読みを読み取れません: 読みなし', summary[:failures].sole[:error]
    end

    test 'restarts a crashed browser while registering music post artists' do
      create_music_posts('該当なし')

      _manager, reports = register_artists(search_url('該当なし') => [Ferrum::DeadBrowserError.new, NO_DATA_PAGE])

      assert_empty JoysoundMusicPost.all
      assert(reports.none? { |report| report.key?(:failure_summary) })
    end

    private

    def search_url(name) = JoysoundArtistScraper.search_url(name)

    def search_page(artists)
      links = artists.map { |name, id| "<a href=\"/web/search/artist/#{id}\"><span>新曲あり</span><p>#{name}</p></a>" }
      "<main>#{links.join}</main>"
    end

    def create_music_posts(*artists)
      artists.each do |artist|
        JoysoundMusicPost.create!(
          artist:, title: "#{artist}の曲", producer: '投稿者', delivery_deadline_on: 1.month.from_now.to_date, url: "https://musicpost.example/#{SecureRandom.hex(4)}"
        )
      end
    end

    def artist_page(name, reading)
      <<~HTML
        <main>
          <section><div><h1>#{name}</h1>#{"<p>#{reading}</p>" if reading}</div></section>
          <section><h2>曲一覧</h2><p>(かっこだけの曲名)</p></section>
        </main>
      HTML
    end

    def fetch_readings(pages) = run_scraper(:fetch_artist_readings, HtmlBrowserManager.new(pages))

    def register_artists(pages)
      manager = HtmlBrowserManager.new(pages)
      yield manager if block_given?
      run_scraper(:register_music_post_artists, manager)
    end

    # 使ったブラウザと、報告された進捗を返す。並列にすると 1 つの偽ブラウザを取り合うので、1 件ずつ処理する
    def run_scraper(operation, manager)
      reports = []
      scraper = JoysoundArtistScraper.new(browser_manager_factory: ->(_options, persistent:) { manager if persistent })
      with_singleton_method(JoysoundArtistScraper, :sleep, ->(_seconds) {}) do
        with_singleton_method(DisplayArtist, :progress_thread_count, -> { 1 }) do
          # 1 件ずつ読み書きするので、N+1 の検出から外す
          Prosopite.pause { scraper.public_send(operation, progress: ->(**attributes) { reports << attributes }) }
        end
      end
      [manager, reports]
    end
  end
end
