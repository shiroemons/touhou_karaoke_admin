require 'test_helper'

module Admin
  class LinkPreviewTest < ActiveSupport::TestCase
    # DB に入っている URL の形と、組み直した src
    FRAMES = {
      'https://www.youtube.com/watch?v=D1HAsA0_tBQ' => [:player, 'YouTube', 'https://www.youtube-nocookie.com/embed/D1HAsA0_tBQ'],
      'https://music.youtube.com/watch?v=Ep7RPVcQVxY&list=OLAK5uy_n8-HVN3UUTD2MJcpTKdJTWaYVg21CkLek' =>
        [:player, 'YouTube Music', 'https://www.youtube-nocookie.com/embed/Ep7RPVcQVxY'],
      'https://www.nicovideo.jp/watch/sm44101394' => [:player, 'ニコニコ動画', 'https://embed.nicovideo.jp/watch/sm44101394'],
      'https://www.nicovideo.jp/watch/so1234567' => [:player, 'ニコニコ動画', 'https://embed.nicovideo.jp/watch/so1234567'],
      'https://music.apple.com/jp/album/%E3%82%AB%E3%83%95%E3%82%AB/1438499549?i=1438499550' =>
        [:player, 'Apple Music', 'https://embed.music.apple.com/jp/album/1438499549?i=1438499550'],
      'https://open.spotify.com/track/1pG5tdUY3ohex2yLvGn6hn' => [:player, 'Spotify', 'https://open.spotify.com/embed/track/1pG5tdUY3ohex2yLvGn6hn?theme=0'],
      'https://music.line.me/webapp/track/mt00000000142e7339' =>
        [:player, 'LINE MUSIC', 'https://music.line.me/webapp/embed/track/mt00000000142e7339?isPC=true&autoPlay=false&width=384&height=154'],
      'https://www.clubdam.com/karaokesearch/songleaf.html?requestNo=5920-89' =>
        [:page, 'DAM', 'https://www.clubdam.com/karaokesearch/songleaf.html?requestNo=5920-89'],
      'https://www.clubdam.com/karaokesearch/artistleaf.html?artistCode=141159' =>
        [:page, 'DAM', 'https://www.clubdam.com/karaokesearch/artistleaf.html?artistCode=141159'],
      'https://www.clubdam.com/app/damtomo/karaokeAtDam/MusicDetail.do?contentsId=5441811' =>
        [:page, 'おうちカラオケ', 'https://www.clubdam.com/app/damtomo/karaokeAtDam/MusicDetail.do?contentsId=5441811'],
      'https://musicpost.joysound.com/music/musicId:111606' => [:page, 'ミュージックポスト', 'https://musicpost.joysound.com/music/musicId:111606']
    }.freeze

    test 'every known link builds its frame from the ID only' do
      FRAMES.each do |url, expected|
        preview = LinkPreview.for(url)

        assert_equal expected, [preview&.kind, preview&.label, preview&.src], url
      end
    end

    # 増やしたときに、CSP の許可を忘れない（忘れると、枠だけ出て中身が空になる）
    test 'the frame hosts are exactly the hosts of the frames' do
      assert_equal LinkPreview::FRAME_HOSTS.sort, FRAMES.values.map { |_kind, _label, src| URI.parse(src).host }.uniq.sort
    end

    test 'only the players may open other pages, and the static pages may do nothing' do
      sandboxes = FRAMES.keys.map { |url| LinkPreview.for(url) }.group_by(&:sandbox).transform_values { |previews| previews.map(&:service).uniq }

      assert_equal({ LinkPreview::PLAYER_SANDBOX => %i[youtube youtube_music nicovideo apple_music spotify line_music],
                     'allow-scripts allow-same-origin' => %i[dam_song dam_artist],
                     '' => %i[dam_ouchikaraoke music_post] }, sandboxes)
      assert_not_includes LinkPreview::PLAYER_SANDBOX, 'allow-top-navigation'
    end

    # src は別の窓で開く URL。iframe と同じく、ID から組み直す
    test 'joysound pages are cards that open the page from the ID only' do
      song = LinkPreview.for('https://www.joysound.com/web/search/song/1086911?x=1#y')
      artist = LinkPreview.for('https://www.joysound.com/web/search/artist/225045')

      assert_equal([[:card, :joysound_song, '1086911', 'https://www.joysound.com/web/search/song/1086911'],
                    [:card, :joysound_artist, '225045', 'https://www.joysound.com/web/search/artist/225045']],
                   [song, artist].map { |preview| [preview.kind, preview.service, preview.id, preview.src] })
      assert_not_includes LinkPreview::FRAME_HOSTS, 'www.joysound.com'
    end

    # 元の URL の余分な部分は、src に入らない
    test 'the rest of the URL never reaches the frame' do
      [
        'https://www.youtube.com/watch?v=D1HAsA0_tBQ&autoplay=1#t=1',
        'https://www.youtube.com/watch?v=D1HAsA0_tBQ&list=x"><script>',
        'https://user:pass@www.youtube.com/watch?v=D1HAsA0_tBQ'
      ].each { |url| assert_equal 'https://www.youtube-nocookie.com/embed/D1HAsA0_tBQ', LinkPreview.for(url).src, url }
    end

    test 'any other link stays a plain link' do
      [
        nil, '', '—', 'javascript:alert(1)', 'https://example.com/', 'https://[',
        # https でない・偽のホスト・別のポート
        'http://www.youtube.com/watch?v=D1HAsA0_tBQ',
        'https://www.youtube.com.example.com/watch?v=D1HAsA0_tBQ',
        'https://evil-open.spotify.com/track/1pG5tdUY3ohex2yLvGn6hn',
        'https://www.clubdam.com:8443/karaokesearch/songleaf.html?requestNo=5920-89',
        'https://musicpost.joysound.com@example.com/music/musicId:111606',
        # ID の形が違う・余計なパス・別の種類のページ
        'https://www.youtube.com/@channel',
        'https://music.apple.com/jp/album/name/1438499549',
        'https://music.apple.com/jp/artist/name/1438499549?i=1',
        'https://open.spotify.com/album/1pG5tdUY3ohex2yLvGn6hn',
        'https://open.spotify.com/track/1pG5tdUY3ohex2yLvGn6hn/extra',
        'https://open.spotify.com/track',
        'https://music.line.me/webapp/track/mt0000',
        'https://music.line.me/webapp/track',
        'https://www.clubdam.com/',
        'https://www.clubdam.com/karaokesearch/songleaf.html',
        'https://www.clubdam.com/karaokesearch/songleaf.html?requestNo=5920-89%22onload',
        'https://musicpost.joysound.com/music/musicId:abc',
        'https://musicpost.joysound.com/music/musicId:1/extra',
        'https://musicpost.joysound.com/',
        'https://www.joysound.com/web/search/title/36111',
        'https://www.joysound.com/web/search/song/12345678901',
        'https://www.joysound.com/web/search/song/1%0A2',
        'https://www.joysound.com/'
      ].each { |url| assert_nil LinkPreview.for(url), url.inspect }
    end
  end
end
