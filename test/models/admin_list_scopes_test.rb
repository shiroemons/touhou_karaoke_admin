require 'test_helper'

# 管理画面の一覧フィルターとホームの件数が共用するスコープ
class AdminListScopesTest < ActiveSupport::TestCase
  test 'DAM candidates are registered when a DAM song has the same url' do
    artist = create_display_artist(karaoke_type: 'DAM')
    registered = DamSong.create!(title: '登録済み候補', url: 'https://example.com/dam/1', display_artist: artist)
    unregistered = DamSong.create!(title: '未登録候補', url: 'https://example.com/dam/2', display_artist: artist)
    create_song(display_artist: artist, url: registered.url)
    # 種別が違う配信曲の URL 一致は登録済みにしない
    create_song(display_artist: create_display_artist(karaoke_type: 'JOYSOUND'), url: unregistered.url)

    assert_equal [registered], DamSong.registered.to_a
    assert_equal [unregistered], DamSong.unregistered.to_a
  end

  test 'JOYSOUND candidates are registered when a JOYSOUND song has the same url' do
    registered = JoysoundSong.create!(display_title: '登録済み候補', url: 'https://example.com/joy/1')
    unregistered = JoysoundSong.create!(display_title: '未登録候補', url: 'https://example.com/joy/2')
    create_song(display_artist: create_display_artist(karaoke_type: 'JOYSOUND'), url: registered.url)

    assert_equal [registered], JoysoundSong.registered.to_a
    assert_equal [unregistered], JoysoundSong.unregistered.to_a
  end

  test 'music posts are split into registered, unregistered and missing JOYSOUND url' do
    attributes = { artist: 'テストアーティスト', producer: 'テスト', delivery_deadline_on: 30.days.from_now.to_date }
    registered = JoysoundMusicPost.create!(title: '登録済み', url: 'https://example.com/mp/1', joysound_url: 'https://example.com/joy/mp1', **attributes)
    unregistered = JoysoundMusicPost.create!(title: '未登録', url: 'https://example.com/mp/2', joysound_url: 'https://example.com/joy/mp2', **attributes)
    missing_url = JoysoundMusicPost.create!(title: 'URLなし', url: 'https://example.com/mp/3', **attributes)
    create_song(display_artist: create_display_artist(karaoke_type: 'JOYSOUND(うたスキ)'), url: registered.joysound_url)

    assert_equal [registered], JoysoundMusicPost.registered.to_a
    assert_equal [unregistered], JoysoundMusicPost.unregistered.to_a
    assert_not_includes JoysoundMusicPost.registered.or(JoysoundMusicPost.unregistered), missing_url
  end

  test 'artists waiting for a circle have songs but no circle' do
    waiting = create_display_artist
    create_song(display_artist: waiting)
    with_circle = create_display_artist
    create_song(display_artist: with_circle)
    with_circle.circles << Circle.create!(name: 'テストサークル')
    create_display_artist # 曲のないアーティストは掃除の対象で、サークル設定の対象ではない

    assert_equal [waiting], DisplayArtist.circle_missing_with_songs.to_a
  end

  test 'songs created since a time' do
    recent = create_song
    old = create_song
    old.update_columns(created_at: 8.days.ago) # rubocop:disable Rails/SkipsModelValidations

    assert_includes Song.created_since(7.days.ago), recent
    assert_not_includes Song.created_since(7.days.ago), old
  end
end
