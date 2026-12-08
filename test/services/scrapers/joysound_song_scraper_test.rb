# frozen_string_literal: true

require 'test_helper'
require 'support/html_browser_manager'

module Scrapers
  class JoysoundSongScraperTest < ActiveSupport::TestCase
    GENRE_URL = "#{Constants::Karaoke::Joysound::TOUHOU_GENRE_URL}&page=1".freeze
    TITLE_SEARCH_URL = "#{Constants::Karaoke::Joysound::TOUHOU_TITLE_SEARCH_URL}&page=1".freeze
    TITLE_URL = 'https://www.joysound.com/web/search/title/9990?page=1'

    test 'collects songs from the genre and from the titles outside the genre' do
      manager = browser_manager(
        genre: [song_card(9991, 'ジャンルの曲', '歌手A', tags: %w[スマホサービス 家庭用カラオケ])],
        title: [song_card(9991, 'ジャンルの曲', '歌手A'), song_card(9992, '番組だけの曲', '歌手B')]
      )

      fetch(manager)

      genre_song = JoysoundSong.find_by!(url: song_url(9991))
      title_song = JoysoundSong.find_by!(url: song_url(9992))
      assert_equal 'ジャンルの曲／歌手A', genre_song.display_title
      assert genre_song.smartphone_service_enabled
      assert genre_song.home_karaoke_enabled
      assert_equal '番組だけの曲／歌手B', title_song.display_title
      assert_equal [TITLE_SEARCH_URL, GENRE_URL, TITLE_URL], manager.visits
      assert manager.closed
    end

    test 'updates the existing candidate when the site renames the song' do
      existing = JoysoundSong.create!(display_title: '古い曲名／歌手A', url: song_url(9991))

      fetch(browser_manager(genre: [song_card(9991, '新しい曲名', '歌手A')], title: []))

      assert_equal '新しい曲名／歌手A', existing.reload.display_title
      assert_equal 1, JoysoundSong.where(url: existing.url).count
    end

    test 'reopens a directly fetched song when the page navigates while being read' do
      manager = HtmlBrowserManager.new({ song_url(9993) => song_page('指定した曲', '歌手C') })
      navigate_during_first_read(manager, :at_css)

      fetch_direct(manager, song_url(9993))

      assert_equal '指定した曲／歌手C', JoysoundSong.find_by!(url: song_url(9993)).display_title
      assert_equal [song_url(9993), song_url(9993)], manager.visits
    end

    test 'reopens a directly fetched song that timed out or was not rendered yet' do
      url = song_url(9993)
      manager = HtmlBrowserManager.new({ url => [Ferrum::NavigationTimeoutError.new(url), '<main></main>', song_page('指定した曲', '歌手C')] })

      song = fetch_direct(manager, url)

      assert_equal ['指定した曲／歌手C', url], song.reload.values_at(:display_title, :url)
      assert_equal 3, manager.visits.size
    end

    test 'directly fetching a listed song updates its title and keeps its services' do
      existing = JoysoundSong.create!(display_title: '古い曲名／歌手A', url: song_url(9991), smartphone_service_enabled: true, home_karaoke_enabled: true)

      song = fetch_direct(HtmlBrowserManager.new({ existing.url => song_page('新しい曲名', '歌手A') }), existing.url)

      assert_equal existing, song
      assert_equal ['新しい曲名／歌手A', true, true], existing.reload.values_at(:display_title, :smartphone_service_enabled, :home_karaoke_enabled)
    end

    test 'returns nil without retrying when the directly fetched page does not exist' do
      manager = HtmlBrowserManager.new({ song_url(9994) => '<main><h1>このページは見つかりませんでした</h1></main>' })

      assert_no_difference('JoysoundSong.count') { assert_nil fetch_direct(manager, song_url(9994)) }
      assert_equal [song_url(9994)], manager.visits
    end

    test 'fails when the directly fetched page never shows the song' do
      manager = HtmlBrowserManager.new({ song_url(9994) => '<main></main>' })

      assert_no_difference('JoysoundSong.count') do
        assert_raises(BaseScraper::PageNotReadyError) { fetch_direct(manager, song_url(9994)) }
      end
    end

    private

    def fetch_direct(manager, url)
      with_singleton_method(JoysoundSongScraper, :sleep, ->(_seconds) {}) do
        JoysoundSongScraper.new(browser_manager_factory: ->(_options) { manager }).fetch_song_direct(url:)
      end
    end

    def song_page(title, artist)
      <<~HTML
        <main>
          <table><tr><th>歌手名</th><td><a href="/web/search/artist/1">#{artist}</a></td></tr></table>
          <section id="song-distribution"><div data-testid="card-information"><p>#{title}</p></div></section>
        </main>
      HTML
    end

    def fetch(manager)
      JoysoundSongScraper.new(browser_manager_factory: ->(_options, persistent:) { manager if persistent }).fetch_touhou_songs
    end

    def browser_manager(genre:, title:)
      title_card = '<div data-testid="card-information"><a href="/web/search/title/9990">東方テスト番組</a></div>'
      HtmlBrowserManager.new(
        {
          TITLE_SEARCH_URL => "<h2>番組一覧（1件）</h2>#{title_card}",
          GENRE_URL => "<h2>曲一覧(#{genre.size}件)</h2>#{genre.join}",
          TITLE_URL => "<h2>曲一覧（#{title.size}件）</h2>#{title.join}"
        }
      )
    end

    def song_url(id) = "https://www.joysound.com/web/search/song/#{id}"

    def song_card(id, title, artist, tags: [])
      <<~HTML
        <div data-testid="card-information">
          <a href="/web/search/song/#{id}"><p>#{title}</p><div class="font-medium">#{artist}</div></a>
          #{tags.map { |tag| "<span>#{tag}</span>" }.join}
        </div>
      HTML
    end
  end
end
