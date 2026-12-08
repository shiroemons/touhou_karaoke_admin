require 'test_helper'

class DisplayArtistTest < ActiveSupport::TestCase
  test 'owns circles songs and dam songs' do
    artist = create_display_artist
    circle = Circle.create!(name: '関連サークル')
    song = create_song(display_artist: artist)
    dam_song = DamSong.create!(display_artist: artist, title: 'DAM曲', url: 'https://example.com/dam/song')
    artist.circles << circle

    assert_equal [circle], artist.circles.to_a
    assert_equal [song], artist.songs.to_a
    assert_equal [dam_song], artist.dam_songs.to_a
  end

  test 'orders circles by first linked time' do
    artist = create_display_artist
    later_circle = Circle.create!(name: '後から紐づけ')
    earlier_circle = Circle.create!(name: '先に紐づけ')

    DisplayArtistsCircle.create!(display_artist: artist, circle: later_circle, created_at: 1.day.ago)
    DisplayArtistsCircle.create!(display_artist: artist, circle: earlier_circle, created_at: 2.days.ago)

    assert_equal [earlier_circle, later_circle], artist.reload.circles.to_a
  end

  test 'destroys dependent records' do
    artist = create_display_artist
    circle = Circle.create!(name: '関連サークル')
    create_song(display_artist: artist)
    DamSong.create!(display_artist: artist, title: 'DAM曲', url: 'https://example.com/dam/song')
    artist.circles << circle

    assert_difference -> { Song.count }, -1 do
      assert_difference -> { DamSong.count }, -1 do
        assert_difference -> { DisplayArtistsCircle.count }, -1 do
          artist.destroy!
        end
      end
    end

    assert Circle.exists?(circle.id)
  end

  test 'filters by karaoke type scopes' do
    dam = create_display_artist(karaoke_type: 'DAM', name: 'DAM Artist')
    joysound = create_display_artist(karaoke_type: 'JOYSOUND', name: 'JOYSOUND Artist')
    music_post = create_display_artist(karaoke_type: 'JOYSOUND(うたスキ)', name: 'Music Post Artist')

    assert_includes DisplayArtist.dam, dam
    assert_not_includes DisplayArtist.dam, joysound
    assert_includes DisplayArtist.joysound, joysound
    assert_includes DisplayArtist.music_post, music_post
  end

  test 'filters empty name readings' do
    empty = create_display_artist(name_reading: '')
    filled = create_display_artist(name_reading: 'ずん')

    assert_includes DisplayArtist.name_reading_empty, empty
    assert_not_includes DisplayArtist.name_reading_empty, filled
  end

  test 'calculates progress' do
    assert_equal 96, DisplayArtist.progress_percentage(0, 0)
    assert_equal 52, DisplayArtist.progress_percentage(5, 10)
  end

  # --- 先頭の名前で決まるサークル ---

  test 'links the circle of the leading name on create, exactly once' do
    circle = Circle.create!(name: '東方LostWord')

    artist = create_display_artist(name: '東方LostWord feat.ランコ')

    assert_equal [circle.id], DisplayArtistsCircle.where(display_artist: artist).pluck(:circle_id)
    assert_empty create_display_artist(name: '東方LostWordなんとか').circles
  end

  # 取り込みは、それぞれ違う作り方でアーティストを登録する
  test 'links the circle however the import creates the artist' do
    circle = Circle.create!(name: '東方LostWord')
    name = '東方LostWord feat.ランコ'
    url = -> { "https://example.com/artists/#{SecureRandom.hex(8)}" }
    new_artist = DisplayArtist.new(karaoke_type: 'DAM', name:, url: url.call)

    artists = [
      DisplayArtist.create_or_find_by!(name:, karaoke_type: 'JOYSOUND') { |artist| artist.url = url.call },
      DisplayArtist.find_or_create_by!(karaoke_type: 'DAM', url: url.call) { |artist| artist.name = name },
      DamSong.create!(title: '相乗りで登録', url: 'https://example.com/dam/with-artist', display_artist: new_artist).display_artist
    ]

    assert_equal artists.map(&:id).sort, DisplayArtistsCircle.where(circle:).pluck(:display_artist_id).sort
  end

  test 'keeps the circles given on create' do
    Circle.create!(name: '東方LostWord')
    chosen = Circle.create!(name: '手で選んだサークル')

    artist = create_display_artist(name: '東方LostWord feat.ランコ', circles: [chosen])

    assert_equal [chosen], artist.reload.circles.to_a
  end

  test 'does not link again on update, so a removed circle stays removed' do
    Circle.create!(name: '東方LostWord')
    artist = create_display_artist(name: '東方LostWord feat.ランコ')
    artist.circles = []

    artist.update!(name_reading: 'とうほうろすとわーど')

    assert_empty artist.reload.circles
  end

  # --- 余ったアーティストを自動で消してよいか ---

  test 'an artist with only the automatic circle is as deletable as one without circles' do
    Circle.create!(name: '東方LostWord')

    assert create_display_artist.auto_deletable?
    assert create_display_artist(name: '東方LostWord feat.ランコ').auto_deletable?
  end

  test 'an artist with a manually linked circle is kept' do
    lost_word = Circle.create!(name: '東方LostWord')
    manual = Circle.create!(name: '手で付けたサークル')
    both = create_display_artist(name: '東方LostWord feat.ランコ')
    both.circles << manual

    assert_not create_display_artist(circles: [manual]).auto_deletable?
    assert_not both.auto_deletable?
    # 名前から決まるものではないので、東方LostWord でも手で付けたサークル
    assert_not create_display_artist(name: 'ランコ', circles: [lost_word]).auto_deletable?
  end

  test 'an artist with songs or DAM candidates is kept, except for the song about to be deleted' do
    artist = create_display_artist
    song = create_song(display_artist: artist)

    assert_not artist.auto_deletable?
    assert artist.auto_deletable?(excluding_song_id: song.id)

    DamSong.create!(display_artist: artist, title: 'DAM曲', url: 'https://example.com/dam/song')
    assert_not artist.auto_deletable?(excluding_song_id: song.id)
  end
end
