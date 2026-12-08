require 'test_helper'

class LeadingNameCircleTest < ActiveSupport::TestCase
  test 'finds the circle when the leading name is exactly one of the names' do
    circle = Circle.create!(name: '東方LostWord')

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
      '東方LostWord、ランコ'
    ].each { |name| assert_equal circle, LeadingNameCircle.circle_for(name), name }
  end

  test 'ignores names that only contain or continue the name' do
    Circle.create!(name: '東方LostWord')

    ['東方LostWordなんとか', '東方LostWord なんとか feat.ランコ', 'ランコ feat.東方LostWord', '東方', 'feat.ランコ', '', nil].each do |name|
      assert_nil LeadingNameCircle.circle_for(name), name.inspect
    end
  end

  test 'never creates the circle' do
    assert_no_difference -> { Circle.count } do
      assert_nil LeadingNameCircle.circle_for('東方LostWord feat.ランコ')
    end
  end
end
