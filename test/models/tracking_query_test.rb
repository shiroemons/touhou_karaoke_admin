# frozen_string_literal: true

require 'test_helper'

class TrackingQueryTest < ActiveSupport::TestCase
  DAM_ARTIST_URL = 'https://www.clubdam.com/karaokesearch/artistleaf.html?artistCode=12345'
  JOYSOUND_SONG_URL = 'https://www.joysound.com/web/search/song/1234'

  test 'removes only the tracking query' do
    {
      "#{DAM_ARTIST_URL}&utm_source=x&utm_medium=social" => DAM_ARTIST_URL,
      'https://www.clubdam.com/karaokesearch/artistleaf.html?utm_source=x&artistCode=12345' => DAM_ARTIST_URL,
      "#{JOYSOUND_SONG_URL}?utm_source=x" => JOYSOUND_SONG_URL,
      "#{JOYSOUND_SONG_URL}?UTM_Source=x#songList" => "#{JOYSOUND_SONG_URL}#songList"
    }.each { |input, expected| assert_equal expected, TrackingQuery.remove(input) }
  end

  test 'keeps a url without the tracking query as it is' do
    ['', DAM_ARTIST_URL, "#{JOYSOUND_SONG_URL}?", "#{JOYSOUND_SONG_URL}?a=1&&b=2#top", 'https://example.com/utm_source=x'].each do |url|
      assert_equal url, TrackingQuery.remove(url)
    end
  end

  test 'urls that can be edited by hand are saved without the tracking query' do
    artist = create_display_artist(url: "#{DAM_ARTIST_URL}&utm_source=x")
    dam_artist_url = DamArtistUrl.create!(url: "#{DAM_ARTIST_URL}&utm_source=x")
    music_post = JoysoundMusicPost.create!(
      title: '曲', artist: '歌手', producer: '投稿者', delivery_deadline_on: Date.current, url: 'https://musicpost.example/tracking', joysound_url: "#{JOYSOUND_SONG_URL}?utm_source=x"
    )

    assert_equal DAM_ARTIST_URL, artist.reload.url
    assert_equal DAM_ARTIST_URL, dam_artist_url.reload.url
    assert_equal JOYSOUND_SONG_URL, music_post.reload.joysound_url
    assert_not DamArtistUrl.new(url: "#{DAM_ARTIST_URL}&utm_campaign=y").valid?, '計測用のクエリが違うだけの URL を重複として扱うこと'
  end
end
