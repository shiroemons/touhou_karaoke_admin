require 'test_helper'

module Admin
  class HomeSummaryTest < ActiveSupport::TestCase
    class PathHelpers
      include Rails.application.routes.url_helpers
    end

    # 3 等分をふつうに丸めると 33.3 × 3 = 99.9 になる。端数を配って、合計をちょうど 100.0 にする
    test 'song segment percents add up to exactly 100.0' do
      Badges::KINDS.each_key { |type| create_song(display_artist: create_display_artist(karaoke_type: type)) }

      percents = summary.song_segments.map(&:percent)

      assert_equal 3, percents.size
      assert_in_delta 100.0, percents.sum, 0.0001
      assert(percents.all? { |percent| [33.3, 33.4].include?(percent) }, percents.inspect)
    end

    test 'song segments skip kinds without songs and link to the list narrowed to their kind' do
      2.times { create_song(display_artist: create_display_artist(karaoke_type: 'DAM')) }
      create_song(display_artist: create_display_artist(karaoke_type: 'JOYSOUND(うたスキ)'))

      segments = summary.song_segments

      assert_equal ['DAM', 'JOYSOUND(うたスキ)'], segments.map(&:karaoke_type)
      assert_equal [2, 1], segments.map(&:count)
      assert_equal [66.7, 33.3], segments.map(&:percent)
      assert_equal PathHelpers.new.admin_songs_path(filters: { karaoke_type: 'joysound_music_post' }), segments.last.path
    end

    test 'no songs means no segments' do
      assert_empty summary.song_segments
    end

    private

    def summary
      HomeSummary.new(update_status: nil, counter: nil, helpers: PathHelpers.new)
    end
  end
end
