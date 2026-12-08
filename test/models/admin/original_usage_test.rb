require 'test_helper'

module Admin
  class OriginalUsageTest < ActiveSupport::TestCase
    test 'counts a song once per work and once for each of its original songs' do
      work = create_work('W1', %w[W1-1 W1-2])
      create_work('W2', %w[W2-1])
      use_originals('W1-1', 'W1-2')
      use_originals('W1-1', 'W2-1')

      usage = OriginalUsage.new
      works = works_by_code(usage)

      assert_equal 2, works.fetch(work.code).count
      assert_equal 1, works.fetch('W2').count
      assert_equal({ 'W1-1' => 2, 'W1-2' => 1 }, works.fetch('W1').songs.to_h { |song| [song.record.code, song.count] })
      assert_equal 2, usage.largest_work
      assert_equal 2, usage.largest_song
    end

    test 'keeps the types in the order of the original list and ranks the works inside each type' do
      create_work('P1', %w[P1-1], original_type: 'pc98', series_order: 1)
      create_work('W1', %w[W1-1], series_order: 1)
      create_work('W2', %w[W2-1], series_order: 2)
      create_work('W3', %w[W3-1], series_order: 3)
      use_originals('W3-1')
      2.times { use_originals('P1-1') }

      groups = OriginalUsage.new.groups

      assert_equal %w[Windows作品 PC-98作品], groups.map(&:label)
      # 同じ曲数の原作は、シリーズ順のまま
      assert_equal([%w[W3 W1 W2], %w[P1]], groups.map { |group| codes(group.works) })
      assert_equal([%w[W1 W2 W3], %w[P1]], OriginalUsage.new(order: :original).groups.map { |group| codes(group.works) })
    end

    test 'ranks the songs by usage, and keeps the track order when asked' do
      create_work('W1', %w[W1-3 W1-1 W1-2])
      use_originals('W1-1')
      ranked = OriginalUsage.new
      original = OriginalUsage.new(order: :original)
      songs = ranked.groups.first.works.first.songs

      # コードと曲番が食い違うときは、曲番の順
      assert_equal %w[W1-3 W1-1 W1-2], codes(original.arrange(songs))
      assert_equal %w[W1-1 W1-3 W1-2], codes(ranked.arrange(songs))
      assert_equal %w[W1-1], codes(ranked.top_songs)
    end

    test 'names the works by their full title only where the short title is shared in the type' do
      create_work('W1', %w[W1-1], title: '続き物 第1巻', short_title: '続き物', series_order: 1)
      create_work('W2', %w[W2-1], title: '続き物 第2巻', short_title: '続き物', series_order: 2)
      create_work('W3', %w[W3-1], title: '単独の原作 ～ Single', short_title: '単独', series_order: 3)
      group = OriginalUsage.new.groups.first

      assert_equal(['続き物 第1巻', '続き物 第2巻', '単独'], group.works.map { |work| group.name(work) })
    end

    test 'leaves out duplicated original songs only while no song uses them' do
      create_work('W1', %w[W1-1 W1-2 W1-3])
      create_work('W2', %w[W2-1])
      create_work('W3', [])
      OriginalSong.where(code: %w[W1-2 W1-3 W2-1]).find_each { |song| song.update!(is_duplicate: true) }
      use_originals('W1-2')

      works = works_by_code(OriginalUsage.new)

      assert_equal %w[W1-1 W1-2], codes(works.fetch('W1').songs)
      assert_equal({ 'W1' => 1, 'W2' => 1, 'W3' => 0 }, works.transform_values(&:omitted_count).sort.to_h)
      assert_equal({ 'W1' => false, 'W2' => true, 'W3' => false }, works.transform_values(&:duplicates_only?).sort.to_h)
    end

    test 'keeps オリジナル and その他 apart from the ranking' do
      work = create_work('OT', [], original_type: 'other')
      create_original_song(original: work, code: 'OT-1', title: 'オリジナル', track_number: 1)
      create_original_song(original: work, code: 'OT-2', title: 'その他', track_number: 2)
      use_originals('OT-1')
      2.times { use_originals('OT-2') }

      usage = OriginalUsage.new

      assert_empty usage.groups
      assert_empty usage.top_songs
      assert_empty usage
      assert_equal %w[OT-2 OT-1], codes(usage.unspecified_songs)
    end

    test 'grades the songs by the number of uses' do
      counts = [0, 1, 4, 5, 9, 10, 19, 20, 49, 50, 141]
      levels = counts.map { |count| OriginalUsage::Song.new(record: nil, original: nil, count:).level }

      assert_equal [0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5], levels
    end

    # 東方アレンジ・オリジナルその他・紐付け待ちで、配信曲をもれなく重なりなく分ける
    test 'the totals split every song into exactly one of three' do
      create_work('W1', %w[W1-1])
      other = create_work('OT', [], original_type: 'other')
      create_original_song(original: other, code: 'OT-1', title: 'オリジナル')
      use_originals('W1-1')
      use_originals('OT-1')
      use_originals('W1-1', 'OT-1')
      create_song

      counts = OriginalUsage::TOTALS.index_with { |key| Metrics.fetch(key).count }

      assert_equal({ touhou_arrange_songs: 2, original_or_other_songs: 1, original_missing: 1, unused_original_songs: 0 }, counts)
      assert_equal ::Song.count, counts.except(:unused_original_songs).values.sum
    end

    # 重複の印の付いた原曲は、使われていなくても数えない
    test 'the unused total counts the original songs the chart shows with zero uses' do
      create_work('W1', %w[W1-1 W1-2 W1-3 W1-4])
      OriginalSong.find_by!(code: 'W1-4').update!(is_duplicate: true)
      use_originals('W1-1')

      assert_equal 2, Metrics.fetch(:unused_original_songs).count
      assert_equal(%w[W1-2 W1-3], codes(works_by_code(OriginalUsage.new).fetch('W1').songs.reject(&:used?)))
    end

    private

    def create_work(code, song_codes, **)
      create_original(code:, title: "原作 #{code}", short_title: code, **).tap do |original|
        song_codes.each.with_index(1) { |song_code, index| create_original_song(original:, code: song_code, title: "原曲 #{song_code}", track_number: index) }
      end
    end

    # 続けて作るときの同じクエリは、N+1 として数えない
    def use_originals(*codes)
      Prosopite.pause { create_song.original_songs = OriginalSong.where(code: codes).to_a }
    end

    def works_by_code(usage)
      usage.groups.flat_map(&:works).index_by { |work| work.record.code }
    end

    def codes(items)
      items.map { |item| item.record.code }
    end
  end
end
