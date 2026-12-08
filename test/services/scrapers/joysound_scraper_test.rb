require 'test_helper'
require 'support/html_browser_manager'

module Scrapers
  class JoysoundScraperTest < ActiveSupport::TestCase
    FakeBrowserManager = Struct.new(:buttons) do
      def find_all(selector)
        return buttons if selector == JoysoundScraper::DELIVERY_MODEL_MORE_BUTTON_SELECTOR

        []
      end
    end

    FakeButton = Struct.new(:text, :clicked) do
      def inner_text
        text
      end

      def focus
        self
      end

      def click
        self.clicked = true
      end
    end

    StaticUrlChecker = Struct.new(:responses) do
      def check_url(url)
        responses.fetch(url)
      end
    end

    class ForbiddenBrowserManager
      def method_missing(method_name, ...)
        raise "HTTP-only parser must not use browser manager ##{method_name}"
      end

      def respond_to_missing?(_method_name, _include_private = false)
        true
      end
    end

    class RecordingBrowserManager
      attr_reader :calls

      def initialize
        @calls = []
      end

      def with_browser
        calls << :with_browser
        yield Object.new
      end

      def clear_network_traffic
        calls << :clear_network_traffic
      end

      def visit(url)
        calls << [:visit, url]
      end

      def persistent?
        false
      end
    end

    test 'extract_delivery_models keeps only JOYSOUND model chips' do
      element = Nokogiri::HTML.fragment(<<~HTML)
        <div>
          <li>JOYSOUND X1</li>
          <li>JOYSOUND MAX GO</li>
          <li>JOYSOUND MAX2</li>
          <li>JOYSOUND MAX</li>
          <li>JOYSOUND f1</li>
          <li>JOYSOUND X1</li>
          <li>JOYSOUND X1</li>
          <li>JOYSOUND 響Ⅱ</li>
          <li>※JOYSOUND X1...主にスナック・バー向けモデル</li>
          <li>※JOYSOUND X1...主に宴会場・老健施設向けモデル</li>
          <li>一部の楽曲を除き、全国採点、分析採点、うたスキ動画、スピードコントロール、キーコントロールなどがご利用いただけません。</li>
          <li>通信環境によって歌唱いただけない場合がございます。</li>
          <li>店舗検索結果で「うたスキ」と「うたスキ動画」両方が表示されている店舗で歌唱可能です。</li>
          <li>採点ランキングを見る</li>
        </div>
      HTML

      delivery_models = JoysoundScraper.new.send(:extract_delivery_models, element)

      assert_equal [
        'JOYSOUND X1',
        'JOYSOUND MAX GO',
        'JOYSOUND MAX2',
        'JOYSOUND MAX',
        'JOYSOUND f1',
        'JOYSOUND 響Ⅱ'
      ], delivery_models
    end

    test 'extract_delivery_models keeps legacy JOYSOUND model names' do
      element = Nokogiri::HTML.fragment(<<~HTML)
        <div>
          <li>EnjoyPortable</li>
          <li>EnjoyStage</li>
          <li>HyperJoy V2</li>
          <li>CelebJoyHearts</li>
          <li>HyperJoy Wave</li>
          <li>JEWEL</li>
          <li>CROSSO</li>
        </div>
      HTML

      delivery_models = JoysoundScraper.new.send(:extract_delivery_models, element)

      assert_equal [
        'EnjoyPortable',
        'EnjoyStage',
        'HyperJoy V2',
        'CelebJoyHearts',
        'HyperJoy Wave',
        'JEWEL',
        'CROSSO'
      ], delivery_models
    end

    test 'expand_delivery_model_sections clicks current JOYSOUND other button' do
      other_button = FakeButton.new('その他', false)
      ignored_button = FakeButton.new('歌詞を見る', false)
      scraper = JoysoundScraper.new
      scraper.instance_variable_set(:@browser_manager, FakeBrowserManager.new([other_button, ignored_button]))

      scraper.send(:expand_delivery_model_sections)

      assert other_button.clicked
      assert_not ignored_button.clicked
    end

    test 'HTTP-only delivery model extraction does not use browser manager' do
      element = Nokogiri::HTML.fragment(<<~HTML)
        <div>
          <li>JOYSOUND X1</li>
          <li>採点ランキングを見る</li>
        </div>
      HTML
      scraper = JoysoundScraper.new(browser_manager: ForbiddenBrowserManager.new)

      assert_equal ['JOYSOUND X1'], scraper.send(:extract_delivery_models, element)
    end

    test 'dynamic JOYSOUND song page scraping uses browser manager' do
      browser_manager = RecordingBrowserManager.new
      scraper = JoysoundScraper.new(browser_manager:)
      scraper.define_singleton_method(:song_information) { { '歌手名' => 'テスト歌手', '作曲' => 'テスト作曲者' } }

      scraper.scrape_song_page('https://www.joysound.com/web/search/song/1')

      assert_equal [
        :with_browser,
        :clear_network_traffic,
        [:visit, 'https://www.joysound.com/web/search/song/1']
      ], browser_manager.calls
    end

    SONG_URL = 'https://www.joysound.com/web/search/song/1'.freeze
    EMPTY_PAGE = '<main></main>'.freeze

    test 'reopens a song page that was not rendered yet and registers the song' do
      manager = HtmlBrowserManager.new({ SONG_URL => [EMPTY_PAGE, song_page] })

      scrape_song(manager)

      assert_equal 2, manager.visits.size
      assert Song.exists?(karaoke_type: 'JOYSOUND', url: SONG_URL, title: 'テストJOYSOUND楽曲')
    end

    test 'starts the browser again after it crashed on a song page' do
      manager = HtmlBrowserManager.new({ SONG_URL => [Ferrum::DeadBrowserError.new, song_page] })

      scrape_song(manager)

      assert_equal 2, manager.visits.size
      assert Song.exists?(karaoke_type: 'JOYSOUND', url: SONG_URL, title: 'テストJOYSOUND楽曲')
    end

    test 'fails when the song page never shows the song information' do
      manager = HtmlBrowserManager.new({ SONG_URL => EMPTY_PAGE })

      assert_raises(BaseScraper::PageNotReadyError) { scrape_song(manager) }
      assert_equal 4, manager.visits.size
    end

    test 'fails when the song page never shows the delivery information' do
      page = Nokogiri::HTML(song_page).tap { |document| document.at_css('#song-distribution').remove }.to_html

      assert_raises(BaseScraper::PageNotReadyError) { scrape_song(HtmlBrowserManager.new({ SONG_URL => page })) }
    end

    test 'skips removed pages and songs by other composers without an error' do
      [
        '<main>このページは見つかりませんでした</main>',
        '<main><table><tr><th>歌手名</th><td>歌手</td></tr><tr><th>作曲</th><td>別の作曲者</td></tr></table></main>'
      ].each do |page|
        manager = HtmlBrowserManager.new({ SONG_URL => page })

        assert_no_difference('Song.count') { scrape_song(manager) }
        assert_equal [SONG_URL], manager.visits
      end
    end

    test 'permits a composer regardless of spaces and character width' do
      scraper = JoysoundScraper.new(browser_manager: ForbiddenBrowserManager.new)
      url = 'https://www.joysound.com/web/search/song/1'

      ['ZUN', 'ZUN (上海アリス幻樂団)', 'ZUN（上海アリス幻樂団）', 'ＺＵＮ', 'ZUN, あきやまうに'].each do |composer|
        assert scraper.send(:should_scrape?, composer, url), "#{composer} は対象"
      end
      ['ARM', 'コンプ', 'ZUNDA', '', nil].each do |composer|
        assert_not scraper.send(:should_scrape?, composer, url), "#{composer.inspect} は対象外"
      end
    end

    test 'reuses an existing song when only the artist url changed' do
      karaoke_type = 'JOYSOUND(うたスキ)'
      old_artist_url = 'https://example.com/joysound/artists/old'
      new_artist_url = 'https://example.com/joysound/artists/new'
      song_url = 'https://example.com/joysound/songs/existing'
      artist = create_display_artist(karaoke_type:, name: '既存曲アーティスト', url: old_artist_url)
      existing_song = create_song(display_artist: artist, karaoke_type:, title: '既存曲', url: song_url)
      resolver = JoysoundDisplayArtistResolver.new(
        url_checker: StaticUrlChecker.new(
          {
            old_artist_url => { exists: false, status_code: 404, should_retry: false },
            new_artist_url => { exists: true, status_code: 200, should_retry: false }
          }
        )
      )
      scraper = JoysoundScraper.new(display_artist_resolver: resolver, browser_manager: ForbiddenBrowserManager.new)

      result = scraper.send(
        :find_or_create_song,
        song_attributes: { title: existing_song.title, karaoke_type:, url: song_url, song_number: '12345' },
        artist_attributes: { name: artist.name, url: new_artist_url }
      )

      assert_equal existing_song.id, result.id
      assert_equal 1, Song.where(karaoke_type:, url: song_url, title: existing_song.title).count
      assert_equal '12345', existing_song.reload.song_number
      assert_equal new_artist_url, artist.reload.url
    end

    PageTextBrowserManager = Struct.new(:text) do
      def find(_selector)
        Struct.new(:inner_text).new(text)
      end
    end

    test 'detects missing song pages by the current and legacy JOYSOUND messages' do
      [
        "このページは見つかりませんでした\nURLに間違いがないかご確認のうえ、 再度アクセスをお試しください。",
        'このページは存在しません。',
        'ページが見つかりません'
      ].each do |text|
        scraper = JoysoundScraper.new(browser_manager: PageTextBrowserManager.new(text))

        assert scraper.send(:missing_page?), "#{text.lines.first.strip} を削除済みページとして判定すること"
      end
    end

    test 'does not treat a song page as missing' do
      scraper = JoysoundScraper.new(browser_manager: PageTextBrowserManager.new("楽曲情報\n歌手名\tYEKProject"))

      assert_not scraper.send(:missing_page?)
    end

    test 'creates a new song for an existing artist' do
      karaoke_type = 'JOYSOUND(うたスキ)'
      artist_url = 'https://example.com/joysound/artists/existing'
      artist = create_display_artist(karaoke_type:, name: '登録済みアーティスト', url: artist_url)
      scraper = JoysoundScraper.new(browser_manager: ForbiddenBrowserManager.new)

      song = scraper.send(
        :find_or_create_song,
        song_attributes: { title: '新曲', karaoke_type:, url: 'https://example.com/joysound/songs/new', song_number: '' },
        artist_attributes: { name: artist.name, url: artist_url }
      )

      assert song.persisted?
      assert_equal artist.id, song.display_artist_id
    end

    test 'creates a new song and a new artist' do
      karaoke_type = 'JOYSOUND(うたスキ)'
      artist_url = 'https://example.com/joysound/artists/brand-new'
      scraper = JoysoundScraper.new(browser_manager: ForbiddenBrowserManager.new)

      song = scraper.send(
        :find_or_create_song,
        song_attributes: { title: '新規アーティストの新曲', karaoke_type:, url: 'https://example.com/joysound/songs/brand-new', song_number: '' },
        artist_attributes: { name: '新規アーティスト', url: artist_url }
      )

      assert song.persisted?
      assert_equal '新規アーティスト', song.display_artist.name
      assert_equal artist_url, song.display_artist.url
    end

    # 並列の取り込みで余ったアーティストは消す。登録のときに付いたサークルは、残す理由にしない
    test 'deletes a leftover artist with only the automatic circle, and keeps one with a manual circle' do
      Circle.create!(name: '東方LostWord')
      leftover = create_display_artist(name: '東方LostWord feat.ランコ')
      manual = create_display_artist(circles: [Circle.create!(name: '手で付けたサークル')])
      scraper = JoysoundScraper.new(browser_manager: ForbiddenBrowserManager.new)

      scraper.send(:destroy_orphan_display_artist, leftover)
      scraper.send(:destroy_orphan_display_artist, manual)

      assert_not DisplayArtist.exists?(leftover.id)
      assert DisplayArtist.exists?(manual.id)
    end

    test 'raises when a Music Post URL belongs to another song' do
      karaoke_type = 'JOYSOUND(うたスキ)'
      other_song = create_song(karaoke_type:, display_artist: create_display_artist(karaoke_type:))
      music_post_url = 'https://example.com/music-post/already-linked'
      SongWithJoysoundUtasuki.create!(song: other_song, url: music_post_url, delivery_deadline_date: Date.current)
      song = create_song(karaoke_type:, display_artist: create_display_artist(karaoke_type:))
      music_post = JoysoundMusicPost.create!(
        title: 'URL競合Music Post',
        artist: 'テストアーティスト',
        producer: 'producer',
        delivery_deadline_on: Date.current,
        url: music_post_url
      )
      scraper = JoysoundScraper.new(browser_manager: ForbiddenBrowserManager.new)

      assert_raises(SongWithJoysoundUtasuki::Conflict) do
        scraper.send(:update_song_with_joysound_utasuki, song, music_post)
      end

      assert_nil song.reload.song_with_joysound_utasuki
    end

    private

    def song_page = Rails.root.join('test/fixtures/html/joysound_song_detail.html').read

    def scrape_song(manager)
      with_singleton_method(JoysoundScraper, :sleep, ->(_seconds) {}) do
        # 配信機種を 1 件ずつ確かめて登録する書き込みなので、N+1 の検出から外す
        Prosopite.pause { JoysoundScraper.new(browser_manager: manager).scrape_song_page(SONG_URL) }
      end
    end
  end
end
