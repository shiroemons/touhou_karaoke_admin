require 'test_helper'

module Admin
  class KaraokeSongBulkEditorTest < ActiveSupport::TestCase
    test 'updates original songs and delivery urls from form rows' do
      song = create_song(title: 'Bulk Edit Song')
      original_song = create_original_song(title: 'Bulk Edit Original')

      result = KaraokeSongBulkEditor.new(actor_name: '管理者').update_from_form_rows(
        song.id => {
          'original_songs' => original_song.title,
          'youtube_url' => ' https://youtube.example/watch ',
          'nicovideo_url' => '',
          'apple_music_url' => '',
          'youtube_music_url' => '',
          'spotify_url' => '',
          'line_music_url' => ''
        }
      )

      assert_empty result.errors
      assert_equal 1, result.updated_count
      assert_equal [original_song], song.reload.original_songs.to_a
      assert_equal 'https://youtube.example/watch', song.youtube_url
    end

    test 'records a change log from a bulk edit that only changes the linked original song' do
      song = create_song
      original_song = create_original_song(title: 'Bulk Original Only Change')

      assert_difference -> { Admin::ChangeLog.count }, 1 do
        result = KaraokeSongBulkEditor.new(actor_name: '管理者').update_from_form_rows(
          song.id => { 'original_songs' => original_song.title }
        )

        assert_empty result.errors
        assert_equal 1, result.updated_count
        assert_equal 0, result.skipped_count
      end

      assert_equal [original_song], song.reload.original_songs.to_a
      assert_equal 'update', Admin::ChangeLog.last.event
    end

    test 'updates rows from exported tsv columns' do
      song = create_song(title: 'TSV Bulk Song')
      original_song = create_original_song(title: 'TSV Bulk Original')
      tsv = [
        KaraokeSongBulkEditor::COLUMNS.join("\t"),
        [
          song.id,
          song.karaoke_type,
          song.display_artist.name,
          song.title,
          original_song.title,
          '',
          'https://nico.example/watch',
          '',
          '',
          '',
          ''
        ].join("\t")
      ].join("\n")

      result = KaraokeSongBulkEditor.new(actor_name: '管理者').update_from_tsv(tsv)

      assert_empty result.errors
      assert_equal 1, result.updated_count
      assert_equal [original_song], song.reload.original_songs.to_a
      assert_equal 'https://nico.example/watch', song.nicovideo_url
    end

    test 'rejects tsv rows with unknown song id without updating valid rows' do
      song = create_song(title: 'TSV Unknown ID Song', youtube_url: '')
      original_song = create_original_song(title: 'TSV Unknown ID Original')
      tsv = [
        KaraokeSongBulkEditor::COLUMNS.join("\t"),
        [
          song.id,
          song.karaoke_type,
          song.display_artist.name,
          song.title,
          original_song.title,
          'https://youtube.example/blocked',
          '',
          '',
          '',
          '',
          ''
        ].join("\t"),
        [
          SecureRandom.uuid,
          song.karaoke_type,
          song.display_artist.name,
          song.title,
          original_song.title,
          '',
          '',
          '',
          '',
          '',
          ''
        ].join("\t")
      ].join("\n")

      result = KaraokeSongBulkEditor.new(actor_name: '管理者').update_from_tsv(tsv)

      assert_equal 1, result.errors.size
      assert_match(/楽曲ID .* が見つかりません。/, result.errors.first)
      assert_equal 0, result.updated_count
      assert_equal 2, result.skipped_count
      assert_empty song.reload.original_songs
      assert_equal '', song.youtube_url
    end

    # 同じ曲の 2 行は後の行が勝ち、履歴も 2 件になっていた。ID が空の行は黙って飛ばしていた。どちらも行番号つきで断る。
    # 値のまったくない行（貼り付けの最後の改行など）は、これまでどおり黙って飛ばす
    test 'rejects tsv rows with a repeated or blank song id, and skips empty rows' do
      song = create_song(title: 'TSV Repeated ID Song', youtube_url: '')
      row = ->(id, youtube) { [id, song.karaoke_type, song.display_artist.name, song.title, '', youtube, '', '', '', '', ''].join("\t") }
      tsv = [KaraokeSongBulkEditor::COLUMNS.join("\t"), row.call(song.id, 'https://youtube.example/first'),
             row.call(song.id, 'https://youtube.example/second'), row.call('', 'https://youtube.example/no-id'), "\t" * 10, ''].join("\n")

      assert_no_difference -> { Admin::ChangeLog.count } do
        result = KaraokeSongBulkEditor.new(actor_name: '管理者').update_from_tsv(tsv)

        assert_equal ["3行目: 楽曲ID #{song.id} が2行目と重なっています。", '4行目: 楽曲IDがありません。'], result.errors
      end
      assert_equal '', song.reload.youtube_url

      preview = KaraokeSongBulkEditor.new(actor_name: '管理者').preview_from_tsv(tsv)
      assert_equal 2, preview.errors.size
    end

    # 見つからない原曲の候補（原曲を全件読んで探す）は、ピッカーのときだけ作る。チェックでは見つからない数だけ読み直さない
    test 'a check with unknown original songs does not search candidates for each of them' do
      song = create_song(title: 'Candidate Free Song')
      statements = []
      count_original_song_reads = lambda do |*, payload|
        statements << payload[:sql] if payload[:sql].include?('FROM "original_songs"')
      end

      ActiveSupport::Notifications.subscribed(count_original_song_reads, 'sql.active_record') do
        result = KaraokeSongBulkEditor.new(actor_name: '管理者').preview_from_form_rows(
          { song.id => { 'original_songs' => '見つからない原曲A/見つからない原曲B/見つからない原曲C' } }
        )
        assert_equal 3, result.errors.size
      end

      assert_operator statements.size, :<=, 1, statements.join("\n")
    end

    test 'deduplicates repeated original song titles in tsv import' do
      song = create_song(title: 'TSV Duplicate Original Song')
      original_song = create_original_song(title: 'TSV Duplicate Original')
      tsv = [
        KaraokeSongBulkEditor::COLUMNS.join("\t"),
        [
          song.id,
          song.karaoke_type,
          song.display_artist.name,
          song.title,
          "#{original_song.title}/#{original_song.title}",
          '',
          '',
          '',
          '',
          '',
          ''
        ].join("\t")
      ].join("\n")

      result = KaraokeSongBulkEditor.new(actor_name: '管理者').update_from_tsv(tsv)

      assert_empty result.errors
      assert_equal 1, result.updated_count
      assert_equal [original_song.code], song.reload.original_songs.map(&:code)
      assert_equal 1, song.songs_original_songs.count
    end

    test 'does not update any rows when an original song title cannot be resolved' do
      song = create_song(youtube_url: '')
      valid_original_song = create_original_song(title: 'Valid Bulk Original')

      result = KaraokeSongBulkEditor.new(actor_name: '管理者').update_from_form_rows(
        song.id => {
          'original_songs' => "#{valid_original_song.title}/Missing Bulk Original",
          'youtube_url' => 'https://youtube.example/blocked'
        }
      )

      assert_equal 1, result.errors.size
      assert_match(/Missing Bulk Original/, result.errors.first)
      assert_empty song.reload.original_songs
      assert_equal '', song.youtube_url
    end

    test 'keeps delimiters inside known original song titles when splitting pasted text' do
      song = create_song
      delimiter_original_song = create_original_song(title: '幽雅に咲かせ、墨染の桜　～ Border of Life')
      other_original_song = create_original_song(title: '妖魔夜行')

      result = KaraokeSongBulkEditor.new(actor_name: '管理者').update_from_form_rows(
        song.id => {
          'original_songs' => "#{delimiter_original_song.title}、#{other_original_song.title}"
        }
      )

      assert_empty result.errors
      assert_equal [delimiter_original_song.code, other_original_song.code].sort, song.reload.original_songs.map(&:code).sort
    end

    test 'keeps ascii comma inside known original song titles when splitting pasted text' do
      song = create_song
      comma_original_song = create_original_song(title: 'My Maid, Sweet Maid')
      other_original_song = create_original_song(title: '妖魔夜行')

      result = KaraokeSongBulkEditor.new(actor_name: '管理者').preview_from_form_rows(
        song.id => {
          'original_songs' => "#{comma_original_song.title},#{other_original_song.title}"
        }
      )

      assert_empty result.errors
      resolved_titles = result.rows.first.fetch(:original_songs).map { |item| item.fetch(:title) }
      assert_equal [comma_original_song.title, other_original_song.title], resolved_titles
      assert_empty song.reload.original_songs
    end

    test 'keeps slash and ampersand inside known original song titles when splitting pasted text' do
      song = create_song
      popularity_original_song = create_original_song(title: '人気爆発／雲居一輪＆雲山')
      other_original_song = create_original_song(title: '少女綺想曲　～ Dream Battle')

      result = KaraokeSongBulkEditor.new(actor_name: '管理者').preview_from_form_rows(
        song.id => {
          'original_songs' => "#{popularity_original_song.title}＆#{other_original_song.title}"
        }
      )

      assert_empty result.errors
      resolved_titles = result.rows.first.fetch(:original_songs).map { |item| item.fetch(:title) }
      assert_equal [popularity_original_song.title, other_original_song.title], resolved_titles
      assert_empty song.reload.original_songs
    end

    test 'resolves multiple original songs with minor title notation differences' do
      song = create_song
      stone_goddess = create_original_song(title: '最後の一人は慣れてるから　～ Stone Goddess')
      owen = create_original_song(title: 'U.N.オーエンは彼女なのか？')

      result = KaraokeSongBulkEditor.new(actor_name: '管理者').preview_from_form_rows(
        song.id => {
          'original_songs' => '最後の一人は慣れてるから 〜Stone Goddess / U.N.オーエンは彼女なのか?'
        }
      )

      assert_empty result.errors
      resolved_titles = result.rows.first.fetch(:original_songs).map { |item| item.fetch(:title) }
      assert_equal [stone_goddess.title, owen.title], resolved_titles
      assert_empty song.reload.original_songs
    end

    test 'limits blank original song option search in title order' do
      create_original_song(title: '000 Blank Option Search', is_duplicate: false)
      expected = OriginalSong.non_duplicated.order(:title).first
      result = KaraokeSongBulkEditor.search_original_song_options('', limit: 1)

      assert_equal [expected], result
    end

    test 'splits pasted original song text on ampersand and normalizes matched titles' do
      song = create_song
      master_spark = create_original_song(title: '恋色マスタースパーク')
      dream_battle = create_original_song(title: '少女綺想曲　～ Dream Battle')

      result = KaraokeSongBulkEditor.new(actor_name: '管理者').preview_from_form_rows(
        song.id => {
          'original_songs' => '恋色マスタースパーク＆少女綺想曲 ～ Dream Battle'
        }
      )

      assert_empty result.errors
      resolved_titles = result.rows.first.fetch(:original_songs).map { |item| item.fetch(:title) }
      assert_equal [master_spark.title, dream_battle.title], resolved_titles
      assert_empty song.reload.original_songs
    end

    test 'resolves newline separated original song text for one song' do
      song = create_song
      first_original_song = create_original_song(title: '改行貼り付け原曲1')
      second_original_song = create_original_song(title: '改行貼り付け原曲2')

      result = KaraokeSongBulkEditor.new(actor_name: '管理者').preview_from_form_rows(
        song.id => {
          'original_songs' => "#{first_original_song.title}\r\n#{second_original_song.title}"
        }
      )

      assert_empty result.errors
      resolved_titles = result.rows.first.fetch(:original_songs).map { |item| item.fetch(:title) }
      assert_equal [first_original_song.title, second_original_song.title], resolved_titles
      assert_empty song.reload.original_songs
    end

    test 'searches original song options with normalized title notation' do
      original_song = create_original_song(title: '最後の一人は慣れてるから　～ Stone Goddess')

      results = KaraokeSongBulkEditor.search_original_song_options('最後の一人は慣れてるから 〜Stone')

      assert_includes results, original_song
    end

    test 'searches original song options when punctuation is omitted' do
      original_song = create_original_song(title: '少女綺想曲　～ Dream Battle')

      results = KaraokeSongBulkEditor.search_original_song_options('少女綺想曲 Dream Battle')

      assert_includes results, original_song
    end

    test 'does not return partially resolved titles for picker text' do
      create_original_song(title: 'U.N.オーエンは彼女なのか？')

      result = KaraokeSongBulkEditor.new(actor_name: '管理者').resolve_original_song_titles(
        'Missing Original / U.N.オーエンは彼女なのか?'
      )

      assert_empty result.fetch(:titles)
      assert_equal ['Missing Original', 'U.N.オーエンは彼女なのか?'], result.fetch(:items).pluck(:input_title)
      assert_equal ['Missing Original', 'U.N.オーエンは彼女なのか？'], result.fetch(:items).pluck(:title)
      assert_equal [false, true], result.fetch(:items).pluck(:exists)
      assert_equal '原曲「Missing Original」が見つかりません。', result.fetch(:items).first.fetch(:error)
      assert_equal 1, result.fetch(:errors).size
      assert_match(/Missing Original/, result.fetch(:errors).first)
    end

    test 'returns candidates for unresolved picker titles' do
      candidate = create_original_song(title: '少女綺想曲　～ Dream Battle')

      result = KaraokeSongBulkEditor.new(actor_name: '管理者').resolve_original_song_titles(
        '少女綺想曲 Dream Battle Extra'
      )

      assert_empty result.fetch(:titles)
      item = result.fetch(:items).first
      assert_equal false, item.fetch(:exists)
      assert_equal candidate.title, item.fetch(:candidates).first.fetch(:title)
    end

    test 'previews each resolved original song without updating records' do
      song = create_song
      first_original_song = create_original_song(title: 'Preview First Original')
      second_original_song = create_original_song(title: 'Preview Second Original')

      result = KaraokeSongBulkEditor.new(actor_name: '管理者').preview_from_form_rows(
        song.id => {
          'original_songs' => "#{first_original_song.title}/#{second_original_song.title}",
          'youtube_url' => 'https://youtube.example/preview'
        }
      )

      assert_empty result.errors
      assert_equal 1, result.checked_count
      resolved_titles = result.rows.first.fetch(:original_songs).map { |item| item.fetch(:title) }
      assert_equal [first_original_song.title, second_original_song.title], resolved_titles
      assert_equal ['youtube_url'], result.rows.first.fetch(:changed_url_columns)
      assert_empty song.reload.original_songs
      assert_equal '', song.youtube_url
    end

    test 'update_original_songs_for links a song to a resolved original song and records a change log' do
      song = create_song(youtube_url: 'https://youtube.example/keep')
      original_song = create_original_song(title: 'Individual Link Original')

      assert_difference -> { Admin::ChangeLog.count }, 1 do
        result = KaraokeSongBulkEditor.new(actor_name: '管理者').update_original_songs_for(song, original_song.title)

        assert_empty result.errors
        assert_equal 1, result.updated_count
        assert_equal 0, result.skipped_count
      end

      assert_equal [original_song], song.reload.original_songs.to_a
      assert_equal 'https://youtube.example/keep', song.youtube_url
      assert_equal 'update', Admin::ChangeLog.last.event
    end

    # 付け替えと履歴は同じトランザクション。履歴が書けなければ、履歴のない付け替えを残さない
    test 'update_original_songs_for leaves the links unchanged when the change log cannot be written' do
      song = create_song
      original_song = create_original_song(title: 'Rolled Back Original')
      record_update = Admin::ChangeLog.method(:record_update!)
      Admin::ChangeLog.define_singleton_method(:record_update!) { |**| raise ActiveRecord::ActiveRecordError, '履歴を書けません' }

      assert_raises(ActiveRecord::ActiveRecordError) do
        KaraokeSongBulkEditor.new(actor_name: '管理者').update_original_songs_for(song, original_song.title)
      end

      assert_empty song.reload.original_songs
    ensure
      Admin::ChangeLog.define_singleton_method(:record_update!, record_update)
    end

    test 'update_original_songs_for skips saving when the requested original songs are unchanged' do
      original_song = create_original_song(title: 'Unchanged Individual Original')
      song = create_song
      song.original_songs = [original_song]

      assert_no_difference -> { Admin::ChangeLog.count } do
        result = KaraokeSongBulkEditor.new(actor_name: '管理者').update_original_songs_for(song, original_song.title)

        assert_empty result.errors
        assert_equal 0, result.updated_count
        assert_equal 1, result.skipped_count
      end

      assert_equal [original_song], song.reload.original_songs.to_a
    end

    test 'update_original_songs_for returns errors and does not change links for an unknown title' do
      original_song = create_original_song(title: 'Known Individual Original')
      song = create_song
      song.original_songs = [original_song]

      assert_no_difference -> { Admin::ChangeLog.count } do
        result = KaraokeSongBulkEditor.new(actor_name: '管理者').update_original_songs_for(song, 'Missing Individual Original')

        assert_equal 1, result.errors.size
        assert_match(/Missing Individual Original/, result.errors.first)
        assert_equal 0, result.updated_count
        assert_equal 0, result.skipped_count
      end

      assert_equal [original_song], song.reload.original_songs.to_a
    end

    test 'update_original_songs_for adds an additional original song alongside an existing one' do
      existing_original_song = create_original_song(title: 'Existing Individual Original')
      additional_original_song = create_original_song(title: 'Additional Individual Original')
      song = create_song
      song.original_songs = [existing_original_song]

      result = KaraokeSongBulkEditor.new(actor_name: '管理者').update_original_songs_for(
        song, "#{existing_original_song.title}/#{additional_original_song.title}"
      )

      assert_empty result.errors
      assert_equal 1, result.updated_count
      assert_equal [existing_original_song.code, additional_original_song.code].sort, song.reload.original_songs.map(&:code).sort
    end

    test 'update_original_songs_for does not touch delivery url columns' do
      song = create_song(
        youtube_url: 'https://youtube.example/untouched',
        nicovideo_url: 'https://nicovideo.example/untouched'
      )
      original_song = create_original_song(title: 'URL Preserving Individual Original')

      result = KaraokeSongBulkEditor.new(actor_name: '管理者').update_original_songs_for(song, original_song.title)

      assert_empty result.errors
      song.reload
      assert_equal 'https://youtube.example/untouched', song.youtube_url
      assert_equal 'https://nicovideo.example/untouched', song.nicovideo_url
    end
  end
end
