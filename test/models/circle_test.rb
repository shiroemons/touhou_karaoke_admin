require 'test_helper'

class CircleTest < ActiveSupport::TestCase
  test 'connects display artists and songs through join records' do
    circle = Circle.create!(name: '上海アリス幻樂団')
    artist = create_display_artist
    song = create_song(display_artist: artist)

    circle.display_artists << artist

    assert_equal [artist], circle.display_artists.to_a
    assert_equal [song], circle.songs.to_a
    assert_equal 1, circle.display_artists_count
    assert_equal 1, circle.songs_count
  end

  test 'orders display artists by first linked time' do
    circle = Circle.create!(name: '並び順サークル')
    later_artist = create_display_artist(name: '後から紐づけ')
    earlier_artist = create_display_artist(name: '先に紐づけ')

    DisplayArtistsCircle.create!(display_artist: later_artist, circle:, created_at: 1.day.ago)
    DisplayArtistsCircle.create!(display_artist: earlier_artist, circle:, created_at: 2.days.ago)

    assert_equal [earlier_artist, later_artist], circle.reload.display_artists.to_a
  end

  test 'destroys join records when destroyed' do
    circle = Circle.create!(name: '削除対象サークル')
    artist = create_display_artist
    circle.display_artists << artist

    assert_difference -> { DisplayArtistsCircle.count }, -1 do
      circle.destroy!
    end

    assert DisplayArtist.exists?(artist.id)
  end

  test 'identifies circles without artists or songs as deletion candidates' do
    empty_circle = Circle.create!(name: '削除候補サークル')
    linked_circle = Circle.create!(name: '削除対象外サークル')
    linked_circle.display_artists << create_display_artist

    assert empty_circle.deletion_candidate?
    assert_not linked_circle.deletion_candidate?
    assert_equal [empty_circle], Circle.deletion_candidates.to_a
  end

  test 'requires a unique name' do
    name = "一意なサークル #{SecureRandom.hex(4)}"
    Circle.create!(name:)
    duplicate = Circle.new(name:)

    assert_not duplicate.valid?
    assert duplicate.errors.added?(:name, :taken, value: name)
  end

  # 保存する名前は空白だけ整える。公式の表記（全角の波線など）は NFKC で変えない
  test 'squishes spaces in the name but keeps the official characters' do
    circle = Circle.create!(name: "　発熱巫女～ず 　 feat.  誰か ")

    assert_equal '発熱巫女～ず feat. 誰か', circle.name
    assert_not Circle.new(name: 'あ' * (Circle::NAME_MAX_LENGTH + 1)).valid?
  end

  test 'treats width, case, wave dashes and spaces as the same name' do
    assert_equal Circle.same_name_key('YEKproject'), Circle.same_name_key('ＹＥＫ Project')
    assert_equal Circle.same_name_key('発熱巫女～ず'), Circle.same_name_key('発熱巫女~ず')
    assert_equal Circle.same_name_key('発熱巫女～ず'), Circle.same_name_key('発熱巫女〜ず')
    # ひらがなとカタカナは別の名前（止めすぎない）
    assert_not_equal Circle.same_name_key('しろくろ'), Circle.same_name_key('シロクロ')
  end

  test 'finds an existing circle with the same name key' do
    existing = Circle.create!(name: '発熱巫女～ず')

    assert_equal existing, Circle.find_same_name(' 発熱巫女~ず ')
    assert_nil Circle.find_same_name('発熱巫女ず')
    assert_nil Circle.find_same_name('　')
  end
end
