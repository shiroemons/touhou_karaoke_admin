require 'test_helper'
require 'support/html_browser_manager'

class JoysoundMusicPostTest < ActiveSupport::TestCase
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

  test 'links music posts to joysound songs beyond the first page of the artist' do
    first = create_unlinked_post('複数ページ', title: '曲1')
    last = create_unlinked_post('複数ページ', title: '曲21')

    manager, reports = link_posts('複数ページ' => [song_list_page(21, 1..20), song_list_page(21, 21..21)])

    assert_equal ['https://www.joysound.com/web/search/song/1', 'https://www.joysound.com/web/search/song/21'],
                 JoysoundMusicPost.where(id: [first, last]).order(:created_at).pluck(:joysound_url)
    assert_equal 2, manager.visits.size
    assert(reports.none? { |report| report.key?(:failure_summary) })
    assert manager.closed
  end

  test 'links a reposted song to the blank post and keeps the url of the older post' do
    old_url = 'https://www.joysound.com/web/search/song/1'
    old_post = create_unlinked_post('再投稿', title: '同じ曲', delivery_deadline_on: 1.month.from_now).tap { |post| post.update!(joysound_url: old_url) }
    new_post = create_unlinked_post('再投稿', title: '同じ曲', delivery_deadline_on: 5.months.from_now)

    link_posts('再投稿' => [song_list_page(2, [2, 1], title: '同じ曲')])

    assert_equal old_url, old_post.reload.joysound_url
    assert_equal 'https://www.joysound.com/web/search/song/2', new_post.reload.joysound_url
  end

  test 'links songs with the same title from the newest song and the latest deadline' do
    old_post = create_unlinked_post('再投稿', title: '同じ曲', delivery_deadline_on: 1.month.from_now)
    new_post = create_unlinked_post('再投稿', title: '同じ曲', delivery_deadline_on: 5.months.from_now)

    link_posts('再投稿' => [song_list_page(3, [3, 2, 1], title: '同じ曲')])

    assert_equal 'https://www.joysound.com/web/search/song/3', new_post.reload.joysound_url
    assert_equal 'https://www.joysound.com/web/search/song/2', old_post.reload.joysound_url
  end

  test 'opens the song list again when the page navigates while being read' do
    post = create_unlinked_post('移動', title: '曲1')

    _manager, reports = link_posts('移動' => [song_list_page(1, 1..1)]) { |browser| navigate_during_first_read(browser, :css) }

    assert_equal 'https://www.joysound.com/web/search/song/1', post.reload.joysound_url
    assert(reports.none? { |report| report.key?(:failure_summary) })
  end

  test 'links the remaining artists and reports the ones whose song list cannot be read' do
    create_unlinked_post('時間切れ', title: '曲1')
    create_unlinked_post('件数不足', title: '曲1')
    linked = create_unlinked_post('残り', title: '曲1')

    manager, reports = link_posts(
      '時間切れ' => [Ferrum::NavigationTimeoutError.new('https://example.com')],
      '件数不足' => [song_list_page(2, 2..2)],
      '残り' => [song_list_page(1, 1..1)]
    )

    assert_equal [linked], JoysoundMusicPost.where.not(joysound_url: '').to_a
    summary = reports.last[:failure_summary]
    assert_equal 2, summary[:failed_count]
    assert_equal DisplayArtist.where(name: %w[時間切れ 件数不足]).ids.sort, summary[:failures].pluck(:record).sort
    assert_includes summary[:failures].pluck(:error), '「件数不足」の曲一覧: 2件中1件しか取得できませんでした'
    assert manager.closed
  end

  test 'does not report an artist page that no longer exists as a failure' do
    post = create_unlinked_post('消えた歌手', title: '曲1')

    manager, reports = link_posts('消えた歌手' => ['<main>このページは見つかりませんでした</main>'])

    assert_equal '', post.reload.joysound_url
    assert_equal 1, manager.visits.size
    assert(reports.none? { |report| report.key?(:failure_summary) })
  end

  private

  def create_unlinked_post(artist, title:, delivery_deadline_on: 1.month.from_now)
    JoysoundMusicPost.create!(
      artist:, title:, producer: '投稿者', delivery_deadline_on:, url: "https://musicpost.example/#{SecureRandom.hex(4)}", joysound_url: ''
    )
  end

  # アーティスト名ごとに曲一覧のページを渡す。使ったブラウザと、報告された進捗を返す。
  # 並列にすると 1 つの偽ブラウザを取り合うので、1 組ずつ処理する
  def link_posts(song_lists)
    pages = song_lists.each_with_index.flat_map do |(name, lists), index|
      artist = create_display_artist(karaoke_type: 'JOYSOUND(うたスキ)', name:, url: "https://www.joysound.com/web/search/artist/#{index}")
      lists.each.with_index(1).map { |list, page| ["#{artist.url}?sortOrder=new&orderBy=desc&page=#{page}", list] }
    end
    manager = HtmlBrowserManager.new(pages.to_h)
    yield manager if block_given?
    reports = []
    with_singleton_method(Scrapers::PagedListCollector, :sleep, ->(_seconds) {}) do
      with_singleton_method(DisplayArtist, :progress_thread_count, -> { 1 }) do
        with_singleton_method(BrowserManager, :new, ->(*_args, **_options) { manager }) do
          JoysoundMusicPost.fetch_music_post_song_joysound_url(progress: ->(**attributes) { reports << attributes })
        end
      end
    end
    [manager, reports]
  end

  def song_list_page(total, ids, title: nil)
    cards = ids.map { |id| "<div data-testid=\"card-information\"><a href=\"/web/search/song/#{id}\"><h3>#{title || "曲#{id}"}</h3></a></div>" }
    "<p>#{total}件(#{ids.min}-#{ids.max}件目表示)</p><div id=\"songList\">#{cards.join}</div>"
  end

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
