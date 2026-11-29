require 'test_helper'

class SongServiceUrlTest < ActiveSupport::TestCase
  test 'youtube keeps only the video id' do
    canonical = 'https://www.youtube.com/watch?v=tUkc2dcWSNo'

    [
      'https://www.youtube.com/watch?v=tUkc2dcWSNo&list=RDtUkc2dcWSNo&start_radio=1',
      'https://www.youtube.com/watch?list=RDtUkc2dcWSNo&v=tUkc2dcWSNo',
      'https://www.youtube.com/watch?v=tUkc2dcWSNo&t=17s',
      'https://youtu.be/tUkc2dcWSNo?si=abcdEFGH1234',
      'https://youtu.be/tUkc2dcWSNo?t=17',
      'https://www.youtube.com/shorts/tUkc2dcWSNo?feature=share',
      'https://www.youtube.com/live/tUkc2dcWSNo?si=abcd',
      'https://www.youtube.com/embed/tUkc2dcWSNo',
      'https://m.youtube.com/watch?v=tUkc2dcWSNo&feature=youtu.be',
      'https://youtube.com/watch?v=tUkc2dcWSNo',
      'http://www.youtube.com/watch?v=tUkc2dcWSNo',
      'HTTPS://WWW.YOUTUBE.COM/watch?v=tUkc2dcWSNo',
      'www.youtube.com/watch?v=tUkc2dcWSNo&list=RDtUkc2dcWSNo',
      "  https://www.youtube.com/watch?v=tUkc2dcWSNo&list=RDtUkc2dcWSNo\n",
      canonical
    ].each do |url|
      assert_equal canonical, SongServiceUrl.youtube(url), url
    end
  end

  test 'nicovideo keeps only the video id' do
    canonical = 'https://www.nicovideo.jp/watch/sm12345678'

    [
      'https://www.nicovideo.jp/watch/sm12345678?ref=search_key_video&playlist=abc&ss_pos=1',
      'https://www.nicovideo.jp/watch/sm12345678#comment',
      'https://nicovideo.jp/watch/sm12345678',
      'https://sp.nicovideo.jp/watch/sm12345678?cp_in=wt_tg',
      'https://nico.ms/sm12345678?from=share',
      canonical
    ].each do |url|
      assert_equal canonical, SongServiceUrl.nicovideo(url), url
    end
    assert_equal 'https://www.nicovideo.jp/watch/nm1234567', SongServiceUrl.nicovideo('https://www.nicovideo.jp/watch/nm1234567?ref=x')
    assert_equal 'https://www.nicovideo.jp/watch/so1234567', SongServiceUrl.nicovideo('https://www.nicovideo.jp/watch/so1234567?ref=x')
  end

  test 'apple music keeps the path and only the track query' do
    canonical = 'https://music.apple.com/jp/album/%E6%9D%B1%E6%96%B9/1234567890?i=1234567891'

    assert_equal canonical, SongServiceUrl.apple_music(canonical)
    assert_equal canonical, SongServiceUrl.apple_music('https://music.apple.com/jp/album/%E6%9D%B1%E6%96%B9/1234567890?ls=1&i=1234567891&uo=4')
    # ブラウザからコピーした日本語入りの URL も、保存済みの URL と同じ %E3… の形にする
    assert_equal canonical, SongServiceUrl.apple_music('https://music.apple.com/jp/album/東方/1234567890?i=1234567891')
    assert_equal 'https://music.apple.com/jp/song/name/1234567891', SongServiceUrl.apple_music('https://music.apple.com/jp/song/name/1234567891?ls=1')
  end

  test 'youtube music keeps the video id and only an album playlist' do
    with_album = 'https://music.youtube.com/watch?v=gWY9yFfTVzw&list=OLAK5uy_mw6xPWD9QoTbWX4pYqRYGZTK8LTOWcvGw'

    assert_equal with_album, SongServiceUrl.youtube_music(with_album)
    assert_equal with_album, SongServiceUrl.youtube_music("#{with_album}&si=abcd")
    assert_equal with_album, SongServiceUrl.youtube_music('https://music.youtube.com/watch?list=OLAK5uy_mw6xPWD9QoTbWX4pYqRYGZTK8LTOWcvGw&v=gWY9yFfTVzw')
    assert_equal 'https://music.youtube.com/watch?v=gWY9yFfTVzw', SongServiceUrl.youtube_music('https://music.youtube.com/watch?v=gWY9yFfTVzw&si=abcd')
    assert_equal 'https://music.youtube.com/watch?v=gWY9yFfTVzw', SongServiceUrl.youtube_music('https://music.youtube.com/watch?v=gWY9yFfTVzw&list=RDAMVMgWY9yFfTVzw')
  end

  test 'spotify drops the share query and the locale segment' do
    canonical = 'https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC'

    [
      'https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC?si=1a2b3c4d5e6f',
      'https://open.spotify.com/intl-ja/track/4uLU6hMCjMI75M1A2tKUQC?si=1a2b3c4d5e6f',
      'https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC?context=spotify%3Aalbum%3Aabc',
      canonical
    ].each do |url|
      assert_equal canonical, SongServiceUrl.spotify(url), url
    end
  end

  test 'line music drops the query of a webapp url' do
    canonical = 'https://music.line.me/webapp/track/mt00000000142e768d'

    assert_equal canonical, SongServiceUrl.line_music(canonical)
    assert_equal canonical, SongServiceUrl.line_music("#{canonical}?cc=JP&from=share")
  end

  # 検索用データの書き出しで使う。動画を指していない URL は nil（書き出しを止めずに飛ばせるように）
  test 'extracts video ids and returns nil for urls without a video' do
    assert_equal 'tUkc2dcWSNo', SongServiceUrl::VideoId.youtube('https://www.youtube.com/watch?v=tUkc2dcWSNo')
    assert_equal 'tUkc2dcWSNo', SongServiceUrl::VideoId.youtube('https://www.youtube.com/watch?list=RDtUkc2dcWSNo&v=tUkc2dcWSNo')
    assert_equal 'tUkc2dcWSNo', SongServiceUrl::VideoId.youtube(' https://youtu.be/tUkc2dcWSNo?si=abc ')
    assert_equal 'sm12345678', SongServiceUrl::VideoId.nicovideo('https://www.nicovideo.jp/watch/sm12345678')
    assert_equal 'so1234567', SongServiceUrl::VideoId.nicovideo('https://www.nicovideo.jp/watch/so1234567')

    ['https://www.youtube.com/@channel', 'https://www.youtube.com/playlist?list=PLxxxx', 'https://youtube.example/v', 'あとで探す', '', nil].each do |url|
      assert_nil SongServiceUrl::VideoId.youtube(url), url.inspect
    end
    ['https://www.nicovideo.jp/user/123', 'https://www.nicovideo.jp/watch/1234567890', '', nil].each do |url|
      assert_nil SongServiceUrl::VideoId.nicovideo(url), url.inspect
    end
  end

  # コピーで紛れ込みやすい全角スペース・ノーブレークスペース・ゼロ幅の文字も、半角の空白と同じく前後から取る
  test 'strips surrounding blanks including full width and zero width ones' do
    canonical = 'https://www.youtube.com/watch?v=tUkc2dcWSNo'
    blanks = [" ", "\t", "\n", "\r\n", "　", " ", "​", "﻿"]

    blanks.each do |blank|
      assert_equal canonical, SongServiceUrl.youtube("#{blank}#{canonical}#{blank}"), blank.inspect
    end
    # 知らない形の URL でも取る（URL の途中の文字はそのまま）
    assert_equal 'https://example.com/a b', SongServiceUrl.normalize(:spotify_url, "　​ https://example.com/a b  　")
    assert_equal '', SongServiceUrl.normalize(:line_music_url, "　​ ")
  end

  # 知らない形は推測で書き換えない（空白だけ取る）
  test 'leaves urls it does not know as they are' do
    {
      youtube_url: ['https://www.youtube.com/@channel', 'https://www.youtube.com/playlist?list=PLxxxx', 'https://www.youtube.com/watch?v=short', 'https://youtube.example/v'],
      nicovideo_url: ['https://www.nicovideo.jp/user/123', 'https://www.nicovideo.jp/watch/1234567890'],
      apple_music_url: ['https://music.apple.example/song?i=1'],
      youtube_music_url: ['https://music.youtube.com/playlist?list=OLAK5uy_abc', 'https://www.youtube.com/watch?v=tUkc2dcWSNo&list=OLAK5uy_abc'],
      spotify_url: ['https://spotify.link/abcdEFGH', 'https://open.spotify.example/track?si=1'],
      line_music_url: ['https://music.line.me/launch?target=track&item=mt00000000142e768d&cc=JP']
    }.each do |column, urls|
      urls.each do |url|
        assert_equal url, SongServiceUrl.normalize(column, " #{url} "), "#{column}: #{url}"
      end
    end
    assert_equal '', SongServiceUrl.youtube('  ')
    assert_equal 'あとで探す', SongServiceUrl.youtube('あとで探す')
    assert_equal 'https://www.youtube.com/watch?v=%zz', SongServiceUrl.youtube('https://www.youtube.com/watch?v=%zz')
  end
end
