# frozen_string_literal: true

require 'test_helper'

module Admin
  class ResourceIndexQueryTest < ActiveSupport::TestCase
    test 'count association sort uses distinct count and groups by primary key' do
      query = ResourceIndexQuery.new(
        resource: ResourceRegistry.fetch(:circle),
        params: { sort: 'display_artists_count', direction: 'desc' },
        scope: Circle.all,
        per_page_options: [24]
      )

      sql = query.ordered_scope.to_sql

      assert_match(/LEFT OUTER JOIN .*display_artists_circles/i, sql)
      assert_match(/LEFT OUTER JOIN .*display_artists/i, sql)
      assert_match(/GROUP BY .*"circles"."id"/i, sql)
      assert_match(/COUNT\(DISTINCT .*"display_artists"."id"\) DESC/i, sql)
    end

    test 'belongs to association sort joins the association and orders by its display column' do
      query = ResourceIndexQuery.new(
        resource: ResourceRegistry.fetch(:song),
        params: { sort: 'display_artist', direction: 'asc' },
        scope: Song.all,
        per_page_options: [24]
      )

      sql = query.ordered_scope.to_sql

      assert_match(/LEFT OUTER JOIN .*"display_artists"/i, sql)
      assert_match(/ORDER BY .*"display_artists"."name" ASC/i, sql)
    end

    test 'includes combined with association filters does not duplicate records' do
      artist = create_display_artist(name: 'Join Duplicate Artist')
      artist.circles << Circle.create!(name: 'Join Duplicate Circle A')
      artist.circles << Circle.create!(name: 'Join Duplicate Circle B')

      query = ResourceIndexQuery.new(
        resource: ResourceRegistry.fetch(:display_artist),
        params: { filters: { circles: 'present' } },
        scope: DisplayArtist.where(id: artist.id),
        per_page_options: [24]
      )

      assert_equal [artist.id], query.records.map(&:id)
      assert_equal 1, query.total_count
    end

    test 'filtered totals and pagination are calculated from filtered scope' do
      matched = [
        Circle.create!(name: 'Filtered Count Circle A'),
        Circle.create!(name: 'Filtered Count Circle B'),
        Circle.create!(name: 'Filtered Count Circle C')
      ]
      Circle.create!(name: 'Unmatched Count Circle')

      query = ResourceIndexQuery.new(
        resource: ResourceRegistry.fetch(:circle),
        params: { q: 'Filtered Count', page: 2, per_page: 2, view_mode: 'paginated' },
        scope: Circle.order(:name),
        per_page_options: [2, 24]
      )

      assert_equal 3, query.total_count
      assert_equal 2, query.total_pages
      assert_equal 2, query.page
      assert_equal 2, query.per_page
      assert_equal 'paginated', query.view_mode
      assert_equal [matched.third.id], query.records.map(&:id)
    end

    test 'infinite view mode is default and invalid pagination parameters fall back' do
      query = ResourceIndexQuery.new(
        resource: ResourceRegistry.fetch(:circle),
        params: { page: -1, per_page: 999 },
        scope: Circle.all,
        per_page_options: [24, 48]
      )

      assert_equal 1, query.page
      assert_equal 24, query.per_page
      assert_equal 'infinite', query.view_mode
    end

    test 'songs are found by title, reading, number, artist and original song' do
      artist = create_display_artist(name: '森羅万象', name_reading: 'しんらばんしょう')
      by_title = create_song(display_artist: artist, title: 'ナイト・オブ・ナイツ ～Search～', title_reading: 'ないとおぶないつ', song_number: '1234-56')
      by_original = create_song(title: 'Searchなし曲')
      by_original.original_songs << create_original_song(title: '亡き王女の為のセプテット')
      create_song(title: '関係ない曲')

      {
        'ないと' => by_title, # 読み（ひらがな）
        'ナイトオブ' => by_title, # 読みはひらがなだけだが、カタカナで打ってもひらがなの形で当たる
        '１２３４－５６' => by_title, # 曲番号（全角でも）
        'シンラ' => by_title, # アーティストの読み
        '〜search〜' => by_title, # 波線の文字が違っても、英字の大小が違っても
        '王女' => by_original, # 原曲名
        '森羅 ナイト' => by_title # 語どうしは AND（アーティストと曲名にまたがってよい）
      }.each { |query, song| Prosopite.pause { assert_equal [song.id], song_ids(query), query } } # 同じ形の検索を続けるので N+1 の判定から外す
      assert_empty song_ids('森羅 王女')
    end

    test 'a song with several matching original songs is listed and counted once' do
      song = create_song(title: '重複しない曲')
      2.times { |index| song.original_songs << create_original_song(title: "重複原曲 #{index}") }

      query = song_query('重複原曲')

      assert_equal [song.id], query.records.map(&:id)
      assert_equal 1, query.total_count
      # 外側は JOIN も DISTINCT もしない（関連の条件はサブクエリの中だけ）
      assert_match(/\ASELECT "songs"\.\* FROM "songs" WHERE /, query.ordered_scope.to_sql)
      assert_no_match(/DISTINCT/i, query.ordered_scope.to_sql)
    end

    test 'search adds no queries of its own' do
      create_song(title: 'クエリ数の確認')
      plain = capture_sql_statements { song_query(nil).records.load }
      searched = capture_sql_statements { song_query('クエリ 確認').records.load }

      assert_equal plain.size, searched.size
    end

    test 'every resource with a search definition can be searched' do
      ResourceRegistry.all.values.select { |resource| resource.search.present? }.each do |resource|
        query = ResourceIndexQuery.new(resource:, params: { q: 'あ ア a' }, scope: resource.model.all, per_page_options: [24])

        assert_kind_of Integer, query.total_count, "#{resource.key} の検索"
      end
    end

    private

    def song_query(query)
      ResourceIndexQuery.new(resource: ResourceRegistry.fetch(:song), params: { q: query, view_mode: 'paginated' }, scope: Song.order(:title), per_page_options: [24])
    end

    def song_ids(query)
      song_query(query).records.map(&:id)
    end
  end
end
