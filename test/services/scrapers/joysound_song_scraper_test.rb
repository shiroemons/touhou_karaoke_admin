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
      browser = HtmlBrowserManager.new({ song_url(9993) => '<div data-testid="card-information"><p>指定した曲</p></div>' })
      navigate_during_first_read(browser, :at_css)

      with_singleton_method(JoysoundSongScraper, :sleep, ->(_seconds) {}) do
        with_singleton_method(Ferrum::Browser, :new, ->(**_options) { browser }) do
          JoysoundSongScraper.new.fetch_song_direct(url: song_url(9993))
        end
      end

      assert_equal '指定した曲', JoysoundSong.find_by!(url: song_url(9993)).display_title
      assert_equal [song_url(9993), song_url(9993)], browser.visits
      assert browser.closed
    end

    private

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
