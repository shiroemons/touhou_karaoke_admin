require 'test_helper'

class JoysoundSongTest < ActiveSupport::TestCase
  FakeNode = Struct.new(:content, :children) do
    def at_css(selector)
      children.fetch(selector, nil)
    end

    def inner_text
      content
    end

    def text
      content
    end
  end

  test 'requires display title and url' do
    song = JoysoundSong.new

    assert_not song.valid?
    assert song.errors.added?(:display_title, :blank)
    assert song.errors.added?(:url, :blank)
  end

  test 'requires unique url' do
    existing = JoysoundSong.create!(display_title: '重複防止曲', url: 'https://example.com/joysound/unique')
    duplicate = JoysoundSong.new(display_title: '別曲', url: existing.url)

    assert_not duplicate.valid?
    assert duplicate.errors.added?(:url, :taken, value: existing.url)
  end

  test 'filters enabled service flags' do
    smartphone = JoysoundSong.create!(display_title: 'スマホ曲', url: 'https://example.com/joysound/smartphone', smartphone_service_enabled: true)
    home = JoysoundSong.create!(display_title: '家庭用曲', url: 'https://example.com/joysound/home', home_karaoke_enabled: true)
    disabled = JoysoundSong.create!(display_title: '無効曲', url: 'https://example.com/joysound/disabled')

    assert_includes JoysoundSong.enabled_smartphone_service, smartphone
    assert_not_includes JoysoundSong.enabled_smartphone_service, disabled
    assert_includes JoysoundSong.enabled_home_karaoke, home
    assert_not_includes JoysoundSong.enabled_home_karaoke, disabled
  end

  test 'adds enabled delivery models to matching registered songs' do
    artist = create_display_artist(karaoke_type: 'JOYSOUND')
    song = create_song(display_artist: artist, karaoke_type: 'JOYSOUND', title: '配信曲', url: 'https://example.com/joysound/linked')
    smartphone = create_delivery_model(karaoke_type: 'JOYSOUND', name: 'スマホサービス')
    home = create_delivery_model(karaoke_type: 'JOYSOUND', name: '家庭用カラオケ')
    JoysoundSong.create!(
      display_title: '配信曲／ZUN',
      url: song.url,
      smartphone_service_enabled: true,
      home_karaoke_enabled: true
    )

    assert_difference -> { SongsKaraokeDeliveryModel.count }, 2 do
      JoysoundSong.add_delivery_model
    end

    assert_equal [home, smartphone].sort_by(&:id), song.reload.karaoke_delivery_models.sort_by(&:id)
  end

  test 'builds display title from title and artist nodes' do
    link = FakeNode.new(nil, {
                          'p' => FakeNode.new('曲名', {}),
                          'div.font-medium' => FakeNode.new('歌手', {})
                        })

    assert_equal '曲名／歌手', JoysoundSong.joysound_display_title(link)
  end
end
