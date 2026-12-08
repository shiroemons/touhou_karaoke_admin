# frozen_string_literal: true

require 'test_helper'
require 'support/html_browser_manager'

module Scrapers
  class DamScraperTest < ActiveSupport::TestCase
    EMPTY_PAGE = '<main></main>'

    setup do
      artist = create_display_artist(karaoke_type: 'DAM')
      @dam_song = DamSong.create!(title: 'テストDAM楽曲', url: "#{Constants::Karaoke::Dam::SONG_URL}1234-56", display_artist: artist)
    end

    test 'reopens a song page that was not rendered yet and registers the song' do
      page = Rails.root.join('test/fixtures/html/dam_song_detail.html').read
      manager = HtmlBrowserManager.new({ @dam_song.url => [EMPTY_PAGE, page] })

      scrape_song(manager)

      assert_equal 2, manager.visits.size
      song = Song.find_by!(karaoke_type: 'DAM', url: @dam_song.url)
      assert_equal %w[テストDAM楽曲 テストダムガッキョク 1234-56], [song.title, song.title_reading, song.song_number]
    end

    test 'fails when the song page never shows the song information' do
      manager = HtmlBrowserManager.new({ @dam_song.url => EMPTY_PAGE })

      assert_raises(BaseScraper::PageNotReadyError) { scrape_song(manager) }
      assert_equal 4, manager.visits.size
    end

    test 'skips a song whose page has been removed' do
      manager = HtmlBrowserManager.new({ @dam_song.url => EMPTY_PAGE }, redirects: { @dam_song.url => DamScraper::MISSING_PAGE_URL })

      assert_no_difference('Song.count') { scrape_song(manager) }
      assert_equal [@dam_song.url], manager.visits
    end

    private

    def scrape_song(manager)
      with_singleton_method(DamScraper, :sleep, ->(_seconds) {}) do
        DamScraper.new(browser_manager: manager).scrape_song_page(@dam_song)
      end
    end
  end
end
