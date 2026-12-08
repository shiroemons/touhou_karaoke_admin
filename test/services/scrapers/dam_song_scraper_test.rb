# frozen_string_literal: true

require 'test_helper'
require 'support/html_browser_manager'

module Scrapers
  class DamSongScraperTest < ActiveSupport::TestCase
    DIRECT_URL = "#{Constants::Karaoke::Dam::SONG_URL}0003-03".freeze

    class FailingBrowser
      attr_reader :quit_called

      def go_to!(_url)
        raise 'navigation failed'
      end

      def quit
        @quit_called = true
      end
    end

    class FakeBrowserManager
      attr_reader :browser

      def initialize(browser)
        @browser = browser
      end

      def with_browser
        yield(browser)
      ensure
        browser.quit
      end
    end

    test 'closes browser for every failed artist song list attempt' do
      artist = create_display_artist(url: 'https://www.clubdam.com/karaokesearch/artistleaf.html?artistCode=test')
      browsers = []
      scraper = DamSongScraper.new(
        browser_manager_factory: lambda do |_options|
          browser = FailingBrowser.new
          browsers << browser
          FakeBrowserManager.new(browser)
        end
      )

      scraper.parse_artist_song_list(artist)

      assert_equal 4, browsers.size
      assert browsers.all?(&:quit_called)
    end

    test 'reopens a directly fetched song that timed out, navigated while being read or was not rendered yet' do
      manager = HtmlBrowserManager.new(
        { DIRECT_URL => [Ferrum::NavigationTimeoutError.new(DIRECT_URL), song_page('', ''), song_page('', ''), song_page('指定した曲', 'テスト歌手')] }
      )
      navigate_during_first_read(manager, :at_css)

      song = fetch_direct(manager)

      assert_equal [DIRECT_URL, '指定した曲', 'テスト歌手'], [song.reload.url, song.title, song.display_artist.name]
      assert_equal [DIRECT_URL] * 4, manager.visits
    end

    test 'returns nil without retrying when the directly fetched song is no longer available' do
      manager = HtmlBrowserManager.new({ DIRECT_URL => '<main></main>' }, redirects: { DIRECT_URL => DamScraper::MISSING_PAGE_URL })

      assert_no_difference('DamSong.count') { assert_nil fetch_direct(manager) }
      assert_equal [DIRECT_URL], manager.visits
    end

    test 'fails when the directly fetched page never shows the song' do
      manager = HtmlBrowserManager.new({ DIRECT_URL => '<main></main>' })

      assert_no_difference('DamSong.count') { assert_raises(BaseScraper::PageNotReadyError) { fetch_direct(manager) } }
    end

    test 'reads the search total and treats no match as zero' do
      assert_equal 1234, DamSongScraper.search_total('「東方プロジェクト」を含む検索結果が1,234件見つかりました。')
      assert_equal 0, DamSongScraper.search_total('「テスト」を含む検索結果は見つかりませんでした。')
      assert_nil DamSongScraper.search_total('ただいまメンテナンス中です')
    end

    test 'collects songs that only appear in a split search' do
      dam = Constants::Karaoke::Dam
      manager = HtmlBrowserManager.new(
        { dam.search_url => search_page('0001-01' => '先頭に出る曲'), dam.search_url(term: 'ッ') => search_page('0002-02' => '語を足すと出る曲') },
        fallback: search_page({})
      )

      DamSongScraper.new(browser_manager_factory: ->(_options, persistent:) { manager if persistent }).fetch_touhou_songs

      songs = DamSong.where(url: %w[0001-01 0002-02].map { |number| "#{dam::SONG_URL}#{number}" })
      assert_equal %w[先頭に出る曲 語を足すと出る曲].sort, songs.pluck(:title).sort
      assert_equal ['テスト歌手'], songs.map { |song| song.display_artist.name }.uniq
      assert DamArtistUrl.exists?(url: "#{dam::BASE_URL}artistleaf.html?artistCode=99999")
      expected_visits = [dam.search_url, dam.search_url(sort: dam::SORT_BY_POPULARITY)] + dam::SEARCH_SPLIT_TERMS.map { |term| dam.search_url(term:) }
      assert_equal expected_visits, manager.visits
      assert manager.closed
    end

    private

    def fetch_direct(manager)
      with_singleton_method(DamSongScraper, :sleep, ->(_seconds) {}) do
        DamSongScraper.new(browser_manager_factory: ->(_options) { manager }).fetch_song(DIRECT_URL)
      end
    end

    def song_page(title, artist)
      <<~HTML
        <div id="anchor-pagetop"><main><div class="content-wrap"><div><div class="main-content"><div class="song-detail">
          <h2>#{title}</h2><div class="artist-detail"><a href="artistleaf.html?artistCode=99999">#{artist}</a></div>
        </div></div></div></div></main></div>
      HTML
    end

    def search_page(songs)
      items = songs.map do |number, title|
        <<~HTML
          <li><div class="result-item-inner">
            <div class="song-name"><a href="songleaf.html?requestNo=#{number}">#{title}</a></div>
            <div class="artist-name"><a href="artistleaf.html?artistCode=99999">テスト歌手</a></div>
          </div></li>
        HTML
      end
      message = songs.any? ? "検索結果が#{songs.size}件見つかりました。" : '見つかりませんでした。'
      <<~HTML
        <div id="anchor-pagetop"><main><div class="content-wrap"><div><div class="main-content">
          <p>#{message}</p><div class="result-wrap"><ul>#{items.join}</ul></div>
        </div></div></div></main></div>
      HTML
    end
  end
end
