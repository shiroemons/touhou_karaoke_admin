# frozen_string_literal: true

require 'test_helper'

module Admin
  module Operations
    class KaraokeCandidateOperationTest < ActiveSupport::TestCase
      DAM_URL = "#{Constants::Karaoke::Dam::SONG_URL}1234-56".freeze
      JOYSOUND_URL = "#{Constants::Karaoke::Joysound::SEARCH_URL}/1234".freeze

      test 'fetches a DAM song by the same URL as the listed candidates' do
        [DAM_URL, "#{DAM_URL}&ref=x", "#{DAM_URL}#top", " #{DAM_URL}\n"].each do |input|
          assert_equal [DAM_URL], fetched_dam_urls(input), input
        end
      end

      test 'rejects a URL that is not a DAM song' do
        [nil, 'https://example.com/not-dam', Constants::Karaoke::Dam::SONG_URL, "#{DAM_URL}abc"].each do |input|
          error = assert_raises(OperationRunner::InputError, input.inspect) { fetched_dam_urls(input) }
          assert_equal 'DAMの楽曲URLではありません。', error.message
        end
      end

      test 'fetches a JOYSOUND song by the same URL as the listed candidates' do
        [JOYSOUND_URL, "#{JOYSOUND_URL}?ref=x", "#{JOYSOUND_URL}/", "#{JOYSOUND_URL}/?ref=x", "#{JOYSOUND_URL}#song-distribution", " #{JOYSOUND_URL}\n"].each do |input|
          assert_equal [JOYSOUND_URL], fetched_joysound_urls(input), input
        end
      end

      test 'rejects a URL that is not a JOYSOUND song' do
        search_url = Constants::Karaoke::Joysound::SEARCH_URL
        [nil, 'https://example.com/not-joysound', "#{search_url}/", "#{search_url}?keyword=1", "#{JOYSOUND_URL}/abc", "#{JOYSOUND_URL}abc"].each do |input|
          error = assert_raises(OperationRunner::InputError, input.inspect) { fetched_joysound_urls(input) }
          assert_equal 'JOYSOUNDの楽曲URLではありません。', error.message
        end
      end

      private

      # 操作が取得に渡した URL を返す（外部サイトには触らない）
      def fetched_dam_urls(input)
        [].tap do |urls|
          with_singleton_method(DamSong, :fetch_dam_song, ->(url) { urls << url }) { operation(dam_song_url: input).fetch_dam_song }
        end
      end

      def fetched_joysound_urls(input)
        [].tap do |urls|
          with_singleton_method(JoysoundSong, :fetch_joysound_song_direct, ->(url:) { urls << url }) { operation(joysound_url: input).fetch_joysound_detail }
        end
      end

      def operation(**operation_fields) = KaraokeCandidateOperation.new(params: { operation_fields: })
    end
  end
end
