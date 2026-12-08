require 'test_helper'

module Admin
  class LinkPreviewsHelperTest < ActionView::TestCase
    include Admin::IconsHelper
    include Turbo::FramesHelper

    # 外へのリンクは http・https のときだけ。javascript: などは押せる形にしない
    test 'external links are made only for http and https' do
      render html: admin_external_link('https://example.com/?a=1&b=2')
      assert_select 'a[href="https://example.com/?a=1&b=2"][target="_blank"][rel="noopener"]'
      assert_select '[data-link-preview]', false, '見せ方の分からないリンクには、プレビューを付けない'

      render html: admin_external_link('javascript:alert(1)')
      assert_select 'a', false
      assert_includes rendered, 'javascript:alert(1)'
    end

    # プレビューの中身はリンクの外に置く（リンクの名前は URL のまま）
    test 'a link with a preview keeps its URL as its only name' do
      url = 'https://www.youtube.com/watch?v=D1HAsA0_tBQ'

      render html: admin_external_link(url)

      assert_select '[data-link-preview="YouTube（公式プレーヤー）"]' do
        assert_select '> a', text: url, count: 1
        assert_select 'a *', 0
        assert_select '> template iframe', 1
      end
    end

    test 'a player gets only what it needs' do
      render html: admin_external_link('https://open.spotify.com/track/1pG5tdUY3ohex2yLvGn6hn')

      iframe = css_select('template iframe').first
      assert_equal LinkPreview::PLAYER_SANDBOX, iframe['sandbox']
      assert_equal 'encrypted-media; fullscreen', iframe['allow']
      assert_equal 'strict-origin-when-cross-origin', iframe['referrerpolicy']
      assert_equal '--player-height: 152px', iframe['style']
      assert_equal 'Spotifyのプレビュー', iframe['title']
    end

    # 列の並び（Apple Music が YouTube Music より先）のままだと、高さの違うものが隣り合う
    test 'the players of a song put the videos before the music' do
      song = ::Song.new(youtube_url: 'https://www.youtube.com/watch?v=D1HAsA0_tBQ', nicovideo_url: 'https://www.nicovideo.jp/watch/sm44101394',
                        apple_music_url: 'https://music.apple.com/jp/album/x/1438499549?i=1438499550',
                        youtube_music_url: 'https://music.youtube.com/watch?v=Ep7RPVcQVxY',
                        spotify_url: 'https://open.spotify.com/track/1pG5tdUY3ohex2yLvGn6hn',
                        line_music_url: 'https://music.line.me/webapp/track/mt00000000142e7339')

      assert_equal ['YouTube', 'ニコニコ動画', 'YouTube Music', 'Apple Music', 'Spotify', 'LINE MUSIC'], admin_song_players(song).map(&:first)
    end

    # 幅を URL で決めるプレーヤーだけ、狭い列では縮めて出す
    test 'only the player with a fixed width is scaled' do
      classes = %w[https://open.spotify.com/track/1pG5tdUY3ohex2yLvGn6hn https://music.line.me/webapp/track/mt00000000142e7339]
                .map { |url| Nokogiri::HTML5.fragment(admin_link_preview(LinkPreview.for(url))).at_css('iframe')['class'] }

      assert_equal ['player', 'player player-fixed-width'], classes
    end

    # 空の sandbox は「何も許さない」。属性ごと消えると、逆に全部許してしまう
    test 'a static page cannot run scripts or be operated' do
      render html: admin_external_link('https://musicpost.joysound.com/music/musicId:111606')

      assert_select '[data-link-preview="ミュージックポスト"] template .preview-page[inert] iframe[sandbox=""]:not([allow])', 1
    end

    # スマホ用の表示があるページはプレビューの幅のまま、ないページだけ広く描いて縮める
    test 'only a page without a phone layout is drawn wider' do
      styles = %w[
        https://www.clubdam.com/karaokesearch/songleaf.html?requestNo=5920-89
        https://musicpost.joysound.com/music/musicId:111606
        https://www.clubdam.com/app/damtomo/karaokeAtDam/MusicDetail.do?contentsId=5441811
      ].map { |url| Nokogiri::HTML5.fragment(admin_link_preview(LinkPreview.for(url))).at_css('iframe[data-action="load->link-preview#loaded"]')['style'] }

      assert_equal [nil, nil, '--page-width: 640'], styles
    end

    test 'a joysound link asks our own server for a card and opens the page in a small window' do
      render html: admin_external_link('https://www.joysound.com/web/search/artist/225045')

      assert_select 'template iframe', 0
      assert_select 'template > turbo-frame#admin-joysound-preview-artist-225045[src=?]', admin_joysound_preview_path(kind: 'artist', id: '225045')
      # 読めなかったときも押せるよう、枠の外に置く
      assert_select 'template turbo-frame button', 0
      assert_select 'template button[type="button"][data-action="link-preview#openWindow"][data-link-preview-url-param=?]',
                    'https://www.joysound.com/web/search/artist/225045', text: '小さい窓で開く'
    end

    test 'the copy button names the link it copies' do
      render html: admin_copyable_link('https://example.com/', 'YouTube')

      assert_select 'a[href="https://example.com/"]'
      assert_select 'button[type="button"][aria-label="YouTube の URL をコピー"][data-clipboard-text-value="https://example.com/"]'
    end
  end
end
