# frozen_string_literal: true

require 'test_helper'
require 'support/html_browser_manager'

module Scrapers
  class JoysoundArtistScraperTest < ActiveSupport::TestCase
    EMPTY_PAGE = '<main></main>'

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

    private

    def artist_page(name, reading)
      <<~HTML
        <main>
          <section><div><h1>#{name}</h1>#{"<p>#{reading}</p>" if reading}</div></section>
          <section><h2>曲一覧</h2><p>(かっこだけの曲名)</p></section>
        </main>
      HTML
    end

    # 使ったブラウザと、報告された進捗を返す。並列にすると 1 つの偽ブラウザを取り合うので、1 件ずつ処理する
    def fetch_readings(pages)
      manager = HtmlBrowserManager.new(pages)
      reports = []
      scraper = JoysoundArtistScraper.new(browser_manager_factory: ->(_options, persistent:) { manager if persistent })
      with_singleton_method(JoysoundArtistScraper, :sleep, ->(_seconds) {}) do
        with_singleton_method(DisplayArtist, :progress_thread_count, -> { 1 }) do
          # 1 件ずつ読みを書き込むので、N+1 の検出から外す
          Prosopite.pause { scraper.fetch_artist_readings(progress: ->(**attributes) { reports << attributes }) }
        end
      end
      [manager, reports]
    end
  end
end
