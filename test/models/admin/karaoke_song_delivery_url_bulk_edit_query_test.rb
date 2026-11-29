# frozen_string_literal: true

require 'test_helper'

module Admin
  class KaraokeSongDeliveryUrlBulkEditQueryTest < ActiveSupport::TestCase
    test 'filters sorts and normalizes index params' do
      dam_artist = create_display_artist(karaoke_type: 'DAM', name: 'Delivery Query Artist')
      matching_song = create_song(display_artist: dam_artist, title: 'Delivery Query Match', youtube_url: '', spotify_url: '')
      create_song(display_artist: dam_artist, title: 'Delivery Query Filled', youtube_url: 'https://youtube.example/filled', spotify_url: '')

      query = KaraokeSongDeliveryUrlBulkEditQuery.new(
        scope: Song.all,
        params: {
          q: 'Delivery Query',
          missing_url_columns: %w[youtube_url invalid],
          karaoke_type: 'DAM',
          sort: 'title',
          direction: 'asc',
          page: '1',
          per_page: '25'
        },
        karaoke_type_options: ['DAM']
      )

      assert_equal [matching_song], query.songs.to_a
      assert_equal 50, query.per_page # 件数の指定は受けず、50 件に固定
      assert_equal ['youtube_url'], query.missing_url_columns
      assert_equal 'DAM', query.karaoke_type
      assert_equal 'title', query.sort
      assert_equal 'asc', query.direction
      assert_equal(
        {
          q: 'Delivery Query',
          missing_url_columns: ['youtube_url'],
          karaoke_type: 'DAM',
          sort: 'title',
          direction: 'asc',
          page: '1'
        },
        query.index_params
      )
    end

    test 'rows with the same sort value and title are ordered by id so that pages do not overlap' do
      artist = create_display_artist(name: 'Delivery Tie Artist')
      created_at = 1.day.ago
      songs = Array.new(3) { create_song(display_artist: artist, title: 'Delivery Tie Song', created_at:) }

      query = KaraokeSongDeliveryUrlBulkEditQuery.new(scope: Song.all, params: { q: 'Delivery Tie', sort: 'created_at', direction: 'desc' }, karaoke_type_options: [])

      assert_equal songs.map(&:id).sort, query.songs.map(&:id)
      assert_match(/ORDER BY .*"songs"\."title" ASC, "songs"\."id" ASC/, query.songs.to_sql)
    end

    test 'searches the same fields as the song list and not the url' do
      artist = create_display_artist(name: 'Query Search Artist', name_reading: 'くえりーあーてぃすと')
      matching_song = create_song(display_artist: artist, title: 'Query Search Song', url: 'https://example.com/query-url-only-needle')
      matching_song.original_songs << create_original_song(title: 'Query Original Needle')
      create_song(title: 'Query Unrelated Song')

      search = lambda do |term|
        KaraokeSongDeliveryUrlBulkEditQuery.new(scope: Song.all, params: { q: term }, karaoke_type_options: []).songs.to_a
      end

      assert_equal [matching_song], search.call('くえりーあーてぃすと')
      assert_equal [matching_song], search.call('Original Needle')
      assert_empty search.call('query-url-only-needle')
    end

    test 'falls back invalid scalar params' do
      query = KaraokeSongDeliveryUrlBulkEditQuery.new(
        scope: Song.all,
        params: {
          karaoke_type: 'UNKNOWN',
          sort: 'invalid',
          direction: 'sideways',
          page: '-3'
        },
        karaoke_type_options: ['DAM']
      )

      assert_nil query.karaoke_type
      assert_equal 'created_at', query.sort
      assert_equal 'desc', query.direction
      assert_equal 1, query.page
      assert_equal 50, query.per_page
    end
  end
end
