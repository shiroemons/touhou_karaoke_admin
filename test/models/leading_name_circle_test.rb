require 'test_helper'

class LeadingNameCircleTest < ActiveSupport::TestCase
  test 'finds any registered circle whose name is exactly the leading name' do
    circle = Circle.create!(name: '東方LostWord')
    other = Circle.create!(name: '発熱巫女～ず')

    [
      '東方LostWord',
      '東方LostWord feat.ランコ',
      '東方LostWord　ｆｅａｔ．ランコ',
      '東方ＬｏｓｔＷｏｒｄ ft. ランコ',
      '東方 lostword(ランコ)',
      '東方LostWord（ランコ）',
      '東方LostWord×ランコ',
      '東方LostWord ＆ ランコ',
      '東方LostWord／ランコ',
      '東方LostWord、ランコ',
      '東方LostWord feat.Teresa × 発熱巫女～ず'
    ].each { |name| assert_equal circle, circle_for(name), name }
    assert_equal other, circle_for('発熱巫女〜ず feat.ランコ')
  end

  # 「女」と「f」の間は、正規表現の単語の境目（\b）にならない
  test 'cuts before feat even without a space, but not inside a word' do
    circle = Circle.create!(name: '豚乙女')
    Circle.create!(name: 'de')
    Circle.create!(name: 'Cra')

    assert_equal circle, circle_for('豚乙女feat.ランコ')
    assert_equal circle, circle_for('豚乙女ｆｔ．ランコ')
    %w[defeat Craft 豚乙女feature].each { |name| assert_nil circle_for(name), name }
  end

  test 'prefers the longest name when the circle name has a delimiter in it' do
    short = Circle.create!(name: 'EastNewSound')
    long = Circle.create!(name: 'EastNewSound×Halozy')
    parenthesized = Circle.create!(name: 'いえろ～ぜぶら(あ～るの～と)')

    assert_equal long, circle_for('EastNewSound × Halozy feat.いずみん')
    assert_equal short, circle_for('EastNewSound × ランコ')
    assert_equal parenthesized, circle_for('いえろ～ぜぶら（あ～るの～と） feat.ランコ')
  end

  test 'ignores names that only contain or continue the name, and never creates a circle' do
    Circle.create!(name: '東方LostWord')

    assert_no_difference -> { Circle.count } do
      ['東方LostWordなんとか', '東方LostWord なんとか feat.ランコ', 'ランコ feat.東方LostWord', '東方', 'feat.ランコ', '', nil].each do |name|
        assert_nil circle_for(name), name.inspect
      end
    end
  end

  test 'the candidates are only the artists without a circle' do
    circle = Circle.create!(name: '豚乙女')
    target = create_display_artist(name: '豚乙女 feat.ランコ')
    create_display_artist(name: '豚乙女').circles << Circle.create!(name: '手で選んだサークル')
    create_display_artist(name: '登録のないサークル feat.ランコ')

    assert_equal([[target, circle]], LeadingNameCircle.candidates.map { |candidate| [candidate.artist, candidate.circle] })
  end

  private

  def circle_for(name)
    LeadingNameCircle.new.circle_for(name)
  end
end
