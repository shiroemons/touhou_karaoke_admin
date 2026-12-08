require 'test_helper'
require 'support/html_browser_manager'

class JoysoundMusicPostTest < ActiveSupport::TestCase
  FakeJoysoundBrowser = Struct.new(:pages, :url, :quit_called, :screenshot_path, keyword_init: true) do
    def go_to!(url)
      self.url = url
      pages.fetch(url)
    end

    def css(selector)
      pages.fetch(url).fetch(selector, [])
    end

    def screenshot(path:)
      self.screenshot_path = path
    end

    def quit
      self.quit_called = true
    end
  end

  FakeJoysoundLink = Struct.new(:href, :title, :text) do
    def attribute(name)
      href if name == "href"
    end

    def css(selector)
      return [FakeJoysoundTextNode.new(title)] if selector == "h3, p"

      []
    end

    def inner_text
      text || title
    end
  end

  FakeJoysoundTextNode = Struct.new(:text) do
    def inner_text
      text
    end
  end

  test 'requires core music post attributes' do
    post = JoysoundMusicPost.new

    assert_not post.valid?
    assert post.errors.added?(:title, :blank)
    assert post.errors.added?(:artist, :blank)
    assert post.errors.added?(:producer, :blank)
    assert post.errors.added?(:delivery_deadline_on, :blank)
    assert post.errors.added?(:url, :blank)
  end

  test 'requires unique url' do
    existing = JoysoundMusicPost.create!(
      title: '重複防止曲',
      artist: '重複防止アーティスト',
      producer: '重複防止投稿者',
      delivery_deadline_on: Date.current,
      url: 'https://musicpost.example/unique'
    )
    duplicate = JoysoundMusicPost.new(
      title: '別曲',
      artist: '別アーティスト',
      producer: '別投稿者',
      delivery_deadline_on: Date.current,
      url: existing.url
    )

    assert_not duplicate.valid?
    assert duplicate.errors.added?(:url, :taken, value: existing.url)
  end

  test 'calculates bounded fixed-range progress' do
    assert_equal 96, JoysoundMusicPost.progress_percentage(0, 0)
    assert_equal 8, JoysoundMusicPost.progress_percentage(0, 10)
    assert_equal 52, JoysoundMusicPost.progress_percentage(5, 10)
    assert_equal 96, JoysoundMusicPost.progress_percentage(10, 10)
  end

  test 'links blank music post to current joysound song list result' do
    artist = create_display_artist(
      karaoke_type: 'JOYSOUND(うたスキ)',
      name: 'Current Dom Test Artist',
      url: 'https://www.joysound.com/web/search/artist/999001'
    )
    music_post = JoysoundMusicPost.create!(
      title: 'Current DOM Test Music Post Song',
      artist: artist.name,
      producer: 'Current DOM Test Producer',
      delivery_deadline_on: 1.month.from_now.to_date,
      url: 'https://musicpost.example/music/current-dom-test',
      joysound_url: ''
    )
    search_url = "#{artist.url}?sortOrder=new&orderBy=desc&startIndex=0#songList"
    browser = FakeJoysoundBrowser.new(
      pages: {
        search_url => {
          '#songList [data-testid="card-information"] a[href^="/web/search/song/"]' => [
            FakeJoysoundLink.new('/web/search/song/999002', music_post.title)
          ],
          '#songList a[href*="page="]' => []
        }
      }
    )

    original_browser_new = Ferrum::Browser.method(:new)
    Ferrum::Browser.define_singleton_method(:new) { |*_args, **_kwargs| browser }
    begin
      JoysoundMusicPost.fetch_music_post_song_joysound_url
    ensure
      Ferrum::Browser.define_singleton_method(:new) do |*args, **kwargs, &block|
        original_browser_new.call(*args, **kwargs, &block)
      end
    end

    assert_equal 'https://www.joysound.com/web/search/song/999002', music_post.reload.joysound_url
    assert browser.quit_called
  end

  test 'links the remaining artists after a page navigates while being read' do
    posts = %w[999003 999004].map do |id|
      artist = create_display_artist(karaoke_type: 'JOYSOUND(うたスキ)', url: "https://www.joysound.com/web/search/artist/#{id}")
      JoysoundMusicPost.create!(
        title: "Navigating Song #{id}", artist: artist.name, producer: '投稿者', delivery_deadline_on: 1.month.from_now.to_date,
        url: "https://musicpost.example/music/#{id}", joysound_url: ''
      )
    end
    pages = posts.to_h do |post|
      id = post.url[/\d+\z/]
      ["https://www.joysound.com/web/search/artist/#{id}?sortOrder=new&orderBy=desc&startIndex=0#songList",
       { '#songList [data-testid="card-information"] a[href^="/web/search/song/"]' => [FakeJoysoundLink.new("/web/search/song/#{id}", post.title)] }]
    end
    browser = FakeJoysoundBrowser.new(pages:)
    navigate_during_first_read(browser, :css)

    with_singleton_method(JoysoundMusicPostFetcher, :sleep, ->(_seconds) {}) do
      with_singleton_method(Ferrum::Browser, :new, ->(**_options) { browser }) do
        # 1 件ずつ URL を書き込むので、N+1 の検出から外す
        Prosopite.pause { JoysoundMusicPost.fetch_music_post_song_joysound_url }
      end
    end

    linked_urls = JoysoundMusicPost.where(id: posts.map(&:id)).order(:url).pluck(:joysound_url)
    assert_equal %w[https://www.joysound.com/web/search/song/999003 https://www.joysound.com/web/search/song/999004], linked_urls
    assert_nil browser.screenshot_path, '失敗として扱わないこと'
    assert browser.quit_called
  end

  test 'fetches music posts from every page and updates renamed ones by url' do
    existing = JoysoundMusicPost.create!(
      title: '古い曲名', artist: '歌手', producer: '投稿者', delivery_deadline_on: Date.new(2027, 1, 1), url: 'https://musicpost.example/music/1'
    )
    zun_url = Constants::Karaoke::Joysound::MUSIC_POST_ZUN_URL
    manager = HtmlBrowserManager.new(
      {
        zun_url => music_post_page(21, 1..20),
        zun_url.sub('/page:1?', '/page:2?') => music_post_page(21, 21..21),
        Constants::Karaoke::Joysound::MUSIC_POST_AKIYAMA_URL => music_post_page(0, [])
      }
    )

    with_singleton_method(BrowserManager, :new, ->(*_args, **_options) { manager }) { JoysoundMusicPost.fetch_music_post }

    assert_equal 21, JoysoundMusicPost.where('url LIKE ?', 'https://musicpost.example/music/%').count
    assert_equal ['曲1', Date.new(2027, 3, 31)], existing.reload.values_at(:title, :delivery_deadline_on)
    assert manager.closed
  end

  private

  def music_post_page(total, ids)
    blocks = ids.map do |id|
      <<~HTML
        <div class="music_block"><a href="https://musicpost.example/music/#{id}">詳細</a><div>
          <span class="music_name">曲#{id}</span><span class="artist_name">歌手</span>
          <span class="producer_name">配信ユーザー:投稿者</span><span class="delivery_status">配信期限:2027/03/31</span>
        </div></div>
      HTML
    end
    "<p>検索結果： #{total} 件</p><div id=\"box_music_list_bottom\">#{blocks.join}</div>"
  end
end
