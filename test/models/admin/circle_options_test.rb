# frozen_string_literal: true

require 'test_helper'

module Admin
  class CircleOptionsTest < ActiveSupport::TestCase
    test 'an empty query lists the first circles by name, without a new option' do
      Circle.create!(name: 'B サークル')
      Circle.create!(name: 'A サークル')

      options = CircleOptions.new('', allow_create: true).to_a

      assert_equal(['A サークル', 'B サークル'], options.pluck(:name))
      assert(options.none? { |option| option[:new] })
    end

    test 'the same name comes first, then prefix matches, then the rest, each by name' do
      contains = Circle.create!(name: 'ネオ岸田教団')
      prefix = Circle.create!(name: '岸田教団&THE明星ロケッツ')
      same = Circle.create!(name: '岸田教団')

      options = CircleOptions.new('岸田教団', allow_create: true).to_a

      assert_equal([same.id, prefix.id, contains.id], options.pluck(:id))
      assert(options.none? { |option| option[:new] })
    end

    # 一覧の検索と同じ表記ゆれの吸収で当てる。大文字小文字だけが違う名前も同じ名前とみなし、新規は出さない
    test 'width and case differences find the circle and suppress the new option' do
      circle = Circle.create!(name: 'YEKproject')

      options = CircleOptions.new('ＹＥＫ Project', allow_create: true).to_a

      assert_equal [{ id: circle.id, name: 'YEKproject', artists_count: 0 }], options
    end

    # アーティスト名を貼ったとき、その中に含まれるサークルを出す（新規だけにしない）。短い名前は含まれやすいので使わない
    test 'circles whose name is inside the query come right after the same name' do
      inside = Circle.create!(name: '幽閉サテライト')
      partial = Circle.create!(name: '漢の幽閉サテライト研究会')
      Circle.create!(name: 'の幽')

      options = CircleOptions.new('漢の幽閉サテライト', allow_create: true).to_a

      assert_equal [inside.id, partial.id], options.reject { |option| option[:new] }.pluck(:id)
      assert_equal({ new: true, name: '漢の幽閉サテライト' }, options.last)
    end

    test 'an empty query puts circles inside the artist name first, marked as near' do
      Circle.create!(name: 'A サークル')
      near = Circle.create!(name: 'RD-Sounds')

      options = CircleOptions.new('', allow_create: true, near: 'RD-Sounds feat.めらみぽっぷ').to_a

      assert_equal [{ id: near.id, name: 'RD-Sounds', artists_count: 0, near: true }, { id: Circle.find_by!(name: 'A サークル').id, name: 'A サークル', artists_count: 0 }], options
    end

    test 'near is ignored once something is typed' do
      Circle.create!(name: 'RD-Sounds')

      assert(CircleOptions.new('RD', allow_create: true, near: 'RD-Sounds feat.めらみぽっぷ').to_a.none? { |option| option[:near] })
    end

    test 'a name nobody has gets one new option at the end' do
      Circle.create!(name: '岸田教団')

      options = CircleOptions.new('  岸田  新サークル ', allow_create: true).to_a

      assert_equal [{ new: true, name: '岸田 新サークル' }], options
    end

    test 'no new option when creating is not allowed or the name is too long' do
      assert_empty CircleOptions.new('新しいサークル', allow_create: false).to_a
      assert_empty CircleOptions.new('あ' * (Circle::NAME_MAX_LENGTH + 1), allow_create: true).to_a
    end

    test 'each option says how many artists it has, and the list stops at the limit' do
      circle = Circle.create!(name: '件数サークル 00')
      2.times { circle.display_artists << create_display_artist }
      (1..CircleOptions::LIMIT).each { |index| Circle.create!(name: format('件数サークル %02d', index)) }

      options = CircleOptions.new('件数サークル', allow_create: true).to_a

      assert_equal CircleOptions::LIMIT + 1, options.size
      assert_equal({ id: circle.id, name: '件数サークル 00', artists_count: 2 }, options.first)
      assert_equal({ new: true, name: '件数サークル' }, options.last)
    end
  end
end
