require 'test_helper'

module Admin
  class SongReconciliationQueryTest < ActiveSupport::TestCase
    setup do
      @circle = Circle.create!(name: '照合サークル')
      @dam = create_display_artist
      @joy = create_display_artist(karaoke_type: 'JOYSOUND')
      [@dam, @joy].each { |artist| artist.circles << @circle }
      @query = SongReconciliationQuery.new(Song.all)
    end

    test 'finds both directions and keeps versions separate' do
      dam = create_song(display_artist: @dam, title: 'ＨＥＬＬＯ 〜 world')
      joy = create_song(display_artist: @joy, title: 'hello～・World《本人映像》')
      joy.original_songs << create_original_song
      create_song(display_artist: @dam, title: 'hello～world (Remix)')
      create_song(display_artist: @dam, title: 'hello～world feat.歌手')
      create_song(display_artist: @dam, title: 'hello～world《レコおと》')
      create_song(display_artist: @dam, title: 'hello～world', karaoke_type: 'JOYSOUND(うたスキ)')
      assert_equal([dam], @query.pairs.map { |pair| pair.target.song })
      assert_equal '本人映像・中黒の違い', @query.pairs.first.reason
      assert_equal 'review', @query.pairs.first.confidence
      assert_nil @query.find(joy.id, dam.id)

      dam.original_songs << create_original_song
      joy.original_songs.clear
      assert_equal([joy], @query.for_songs([dam]).map { |pair| pair.target.song })
    end

    test 'distinguishes exact matches, service labels and weaker matches' do
      dam = create_song(display_artist: @dam, title: 'Alegro')
      dam.original_songs << create_original_song
      choices = {
        'Alegro' => 'high', ' ＡＬＥＧＲＯ' => 'high', 'Alegro《レコおと》' => 'review',
        'Alegro《ボーカルアシスト》' => 'review', 'Alegro《レコおと(うたいり)》' => 'review',
        'Alegro《本人歌唱映像》' => 'review', 'Alegro?' => 'reference'
      }
      choices.each_key { |title| create_song(display_artist: @joy, title:) }
      ['Alegro《未知》', 'Alegro Live', 'Alegro～アレンジ～', 'Alegro feat. Me'].each do |title|
        create_song(display_artist: @joy, title:)
      end
      assert_equal(choices, @query.pairs.to_h { |pair| [pair.joy.song.title, pair.confidence] })
    end

    test 'matching originals support video labels and repeated punctuation but not other title differences' do
      original = create_original_song
      dam = create_song(display_artist: @dam, title: '三妖精SAY YA!!!', youtube_url: 'https://www.youtube.com/watch?v=D1HAsA0_tBQ')
      dam.original_songs << original
      choices = {
        '三妖精SAY YA!!《本人映像》' => 'high', '三妖精SAY YA!!!《本人映像》' => 'high',
        '三妖精SAY YA！' => 'high', '三妖精SAY YA?' => 'reference',
        '三妖精SAY YA!!《レコおと》' => 'reference', '三妖精・SAY YA!!' => 'reference',
        '三妖精SAY YA!!!～副題～' => 'reference'
      }
      choices.each_key { |title| create_song(display_artist: @joy, title:).original_songs << original }
      assert_equal(choices, @query.pairs.to_h { |pair| [pair.joy.song.title, pair.confidence] })
    end

    test 'the exact same nonempty original set is required to promote a punctuation variant' do
      dam = create_song(display_artist: @dam, title: 'Example？？', youtube_url: 'https://www.youtube.com/watch?v=D1HAsA0_tBQ')
      joy = create_song(display_artist: @joy, title: 'Example?《本人映像》')
      first = create_original_song
      second = create_original_song
      dam.original_songs = [first, second]
      assert @query.find(dam.id, joy.id).reference?
      joy.original_songs << first
      assert @query.find(dam.id, joy.id).reference?
      joy.original_songs << second
      pair = @query.find(dam.id, joy.id)
      assert_equal 'high', pair.confidence
      assert_equal '原曲一致・本人映像・末尾の「?」の数', pair.reason
    end

    test 'matches credit formatting while protecting different guests and remixes' do
      dam = create_song(display_artist: @dam, title: 'COZMIC DRIVE (feat. 妖狐)')
      dam.original_songs << create_original_song
      accepted = create_song(display_artist: @joy, title: 'COZMIC DRIVE feat.妖狐')
      ['COZMIC DRIVE feat.別人', 'COZMIC DRIVE feat.妖狐 (Remix)', 'COZMIC DRIVE'].each do |title|
        create_song(display_artist: @joy, title:)
      end
      assert_equal accepted, @query.pairs.sole.joy.song
      assert @query.pairs.sole.reference?
      @joy.update!(name: '魂音泉 feat. 妖狐')
      assert_equal 2, @query.pairs.size
    end

    test 'a subtitle can match a bare title but not a different subtitle or version' do
      original = create_original_song
      ['Help me,ERINNNNNN!!', 'Help me,ERINNNNNN!!～翔～', 'Help me,ERINNNNNN!! (feat. ytr) - TOS Remix', '花'].each do |title|
        create_song(display_artist: @dam, title:).original_songs << original
      end
      joy = create_song(display_artist: @joy, title: 'Help me，ERINNNNNN!! ～たすけてえーりん!!～')
      create_song(display_artist: @joy, title: '花?')
      pair = @query.pairs.sole
      assert_equal 'Help me,ERINNNNNN!!', pair.dam.song.title
      assert_equal 'reference', @query.find(pair.dam.song.id, joy.id).confidence
    end

    test 'requires identical nonempty circle sets regardless of order' do
      dam = create_song(display_artist: @dam, title: '共作')
      joy = create_song(display_artist: @joy, title: '共作')
      dam.original_songs << create_original_song
      other = Circle.create!(name: '共作相手')
      @joy.circles << other
      assert_empty @query.pairs
      assert_nil @query.find(dam.id, joy.id)
      @dam.circles = [other, @circle]
      assert_equal 1, @query.pairs.length
      @dam.circles.clear
      @joy.circles.clear
      assert_empty @query.pairs
    end

    test 'compares code sets even when titles or counts match' do
      dam = create_song(display_artist: @dam, title: '曲')
      joy = create_song(display_artist: @joy, title: '曲')
      assert_empty @query.pairs
      first = create_original_song
      second = create_original_song
      dam.original_songs = [first, second]
      joy.original_songs = [second, first]
      assert_empty @query.pairs
      joy.original_songs = [second, create_original_song]
      assert_equal [second.code], @query.pairs.sole.common
      assert_nil SongReconciliationQuery.new(Song.dam).find(dam.id, joy.id)
    end

    test 'fetches multiple matches without per-song queries' do
      original = create_original_song
      songs = Array.new(25) { create_song(display_artist: @dam, title: '同じ曲') }
      2.times { create_song(display_artist: @joy, title: '同じ曲').original_songs << original }
      statements = capture_sql_statements { assert_equal 50, @query.for_songs(songs).size }
      assert_equal(1, statements.count { |sql| sql.include?('FROM "songs_original_songs"') })
    end
  end
end
