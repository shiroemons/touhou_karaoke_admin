require 'test_helper'

module Admin
  class SongReconciliationConcurrencyTest < ActiveSupport::TestCase
    # 別接続で確定済みの中間行を読み直すため、各接続に独立したトランザクションを持たせる。
    self.use_transactional_tests = false

    setup do
      @circle = Circle.create!(name: "同時照合 #{SecureRandom.hex(4)}")
      @artists = %w[DAM JOYSOUND].map do |type|
        create_display_artist(karaoke_type: type).tap { |artist| artist.circles << @circle }
      end
      @songs = @artists.map { |artist| create_song(display_artist: artist, title: '同時照合') }
      @work = create_original
      @songs.each { |song| song.original_songs << create_original_song(original: @work) }
    end

    teardown do
      ChangeLog.where(record_id: @songs.map(&:id)).destroy_all
      DisplayArtist.where(id: @artists).preload(:dam_songs, :display_artists_circles,
                                                songs: %i[song_with_dam_ouchikaraoke song_with_joysound_utasuki songs_karaoke_delivery_models songs_original_songs]).destroy_all
      @circle.destroy!
      Original.preload(original_songs: :songs_original_songs).find(@work.code).destroy!
    end

    test 'opposite decisions for the same pair commit only once' do
      ids = @songs.map(&:id)
      results = race(%w[dam joy]) do |mode|
        Song.transaction do
          pair = SongReconciliationQuery.new(Song.all).find(*ids, lock: true)
          next :resolved unless pair

          plan = SongReconciliation.new(pair, lock: true).select!(mode:, codes: [], columns: [])
          plan.save!(actor_name: 'test')
          :saved
        end
      end
      assert_equal %i[resolved saved], results
      codes = SongsOriginalSong.where(song_id: ids).pluck(:original_song_code)
      assert_equal 2, codes.size
      assert_equal 1, codes.uniq.size
      assert_equal 1, ChangeLog.where(record_id: ids).count
    end

    test 'opposite batches lock overlapping pairs consistently even in reverse order' do
      second = @artists.map { |artist| create_song(display_artist: artist, title: '同時照合その二') }
      second.each { |song| song.original_songs << create_original_song(original: @work) }
      @songs.concat(second)
      query = SongReconciliationQuery.new(Song.all)
      pairs = query.find_many(@songs.map(&:id).each_slice(2).to_a)
      originals = SongReconciliation.catalog(pairs.values.flat_map(&:codes))
      rows = pairs.values.each_with_index.to_h do |pair, i|
        [i.to_s, { 'ids' => pair.ids.values, 'before' => SongReconciliation.new(pair, catalog: originals).fingerprint }]
      end
      results = race(%w[dam joy]) do |mode|
        selected = mode == 'dam' ? rows : rows.to_a.reverse.to_h
        Song.transaction do
          batch = SongReconciliationBatch.new(SongReconciliationQuery.new(Song.all), selected, kind: 'different')
          batch.prepare!(inputs: selected.keys.index_with { { 'mode' => mode } }, lock: true)
          batch.save!(actor_name: 'test', same_song: [], remove: selected.keys)
          :saved
        end
      rescue SongReconciliation::Conflict
        :resolved
      end
      assert_equal %i[resolved saved], results
      assert_equal 2, ChangeLog.where(record_id: @songs.map(&:id)).count
      # 別接続のコミットは準備時の接続に残っているクエリキャッシュには反映されない。
      assert_empty(Song.uncached { query.find_many(pairs.keys) })
    end

    test 'a single update racing a batch on the same pair cannot overwrite its result' do
      ids = @songs.map(&:id)
      pair = SongReconciliationQuery.new(Song.all).find(*ids)
      rows = { '0' => { 'ids' => ids, 'before' => SongReconciliation.new(pair).fingerprint } }
      results = race(%i[single batch]) do |operation|
        query = SongReconciliationQuery.new(Song.all)
        Song.transaction do
          if operation == :batch
            batch = SongReconciliationBatch.new(query, rows, kind: 'different')
            batch.prepare!(inputs: { '0' => { 'mode' => 'dam' } }, lock: true)
            batch.save!(actor_name: 'test', same_song: [], remove: ['0'])
          else
            current = query.find(*ids, lock: true)
            next :resolved unless current

            plan = SongReconciliation.new(current, lock: true).select!(mode: 'joy', codes: [], columns: [])
            plan.save!(actor_name: 'test')
          end
          :saved
        end
      rescue SongReconciliation::Conflict
        :resolved
      end
      assert_equal %i[resolved saved], results
      assert_equal 1, ChangeLog.where(record_id: ids).count
      assert_equal 1, SongsOriginalSong.where(song_id: ids).distinct.count(:original_song_code)
    end

    private

    def race(modes)
      ready = Queue.new
      start = Queue.new
      workers = modes.map do |mode|
        Thread.new do
          ready << true
          start.pop
          Song.connection_pool.with_connection { yield mode }
        end
      end
      2.times { ready.pop }
      2.times { start << true }
      workers.map(&:value).sort
    end
  end
end
