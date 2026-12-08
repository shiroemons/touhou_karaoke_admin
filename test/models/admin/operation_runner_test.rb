require 'test_helper'

module Admin
  class OperationRunnerTest < ActiveSupport::TestCase
    # 書き出す対象は、渡された scope（一覧の条件で絞ったもの）だけ
    test 'exports only the songs in the given scope' do
      artist = create_display_artist(name: 'Export Artist')
      target = create_song(display_artist: artist, title: 'Target Export Song')
      excluded = create_song(display_artist: artist, title: 'Excluded Export Song')
      original_song = create_original_song(title: 'Export Original')
      target.original_songs << original_song
      resource = ResourceRegistry.fetch(:song)
      operation = resource.operations.find { |item| item.key == 'export_songs' }
      progress_id = SecureRandom.uuid

      result = OperationRunner.new(
        resource:,
        operation:,
        record: nil,
        params: { operation_progress_id: progress_id },
        scope: Song.where(id: target.id)
      ).run

      assert_equal 'songs.tsvを生成しました。', result.message
      assert_equal '変更なし（追加・更新・削除はありません）', OperationProgress.read(progress_id)[:detail]
      assert_equal 'songs.tsv', result.download_filename
      assert_includes result.download_data, target.title
      assert_includes result.download_data, original_song.title
      assert_not_includes result.download_data, excluded.title
    end

    test 'shows how many items were checked when a list fetch changes nothing' do
      resource = ResourceRegistry.fetch(:dam_song)
      operation = resource.operations.find { |item| item.key == 'fetch_dam_touhou_songs' }
      progress_id = SecureRandom.uuid
      runner = OperationRunner.new(resource:, operation:, record: nil, params: { operation_progress_id: progress_id }, scope: DamSong.all)

      with_singleton_method(DamSong, operation.method_name, ->(progress: nil) { progress.call(checked_count: 1458) }) { runner.run }

      assert_equal '1,458件を確認、変更なし（追加・更新・削除はありません）', OperationProgress.read(progress_id)[:detail]
    end

    test 'a failing operation marks its progress as failed with the message' do
      resource = ResourceRegistry.fetch(:song)
      operation = resource.operations.find { |item| item.key == 'import_songs_with_original_songs' }
      progress_id = SecureRandom.uuid
      runner = OperationRunner.new(resource:, operation:, record: nil, params: { operation_progress_id: progress_id }, scope: Song.all)

      assert_raises(OperationRunner::InputError) { runner.run }
      assert_equal 'failed', OperationProgress.read(progress_id)[:state]
      assert_equal 'TSVファイルを指定してください。', OperationProgress.read(progress_id)[:detail]
    end

    test 'runs member method operations on the record' do
      first = create_delivery_model(name: 'First', order: 1)
      second = create_delivery_model(name: 'Second', order: 2)
      resource = ResourceRegistry.fetch(:karaoke_delivery_model)
      operation = resource.operations.find { |item| item.key == 'move_higher' }

      result = OperationRunner.new(
        resource:,
        operation:,
        record: second,
        params: { operation_progress_id: SecureRandom.uuid },
        scope: KaraokeDeliveryModel.all
      ).run

      assert_equal '上へ移動を実行しました。', result.message

      # first/second という異なる2レコードをそれぞれ reload しているだけであり、
      # OperationRunner#run（move_higher の実行）自体にN+1は存在しない。
      # ただし同一形状のSELECTが2回発行されるため、Prosopiteがこれを誤ってN+1と検知してしまう。
      # そのため検証目的の reload のみ Prosopite の計測対象から除外する。
      Prosopite.pause do
        assert_operator second.reload.order, :<, first.reload.order
      end
    end

    test 'imports tsv rows and skips missing songs or original titles' do
      artist = create_display_artist(name: 'Import Artist')
      song = create_song(display_artist: artist, title: 'Import Song')
      original_song = create_original_song(title: 'Import Original')
      path = Rails.root.join('tmp', "operation_runner_import_#{SecureRandom.hex(8)}.tsv")
      File.write(path, [
        "id\tkaraoke_type\tdisplay_artist_name\ttitle\toriginal_songs\tyoutube_url\tnicovideo_url\tapple_music_url\tyoutube_music_url\tspotify_url\tline_music_url",
        "#{song.id}\tDAM\tImport Artist\tImport Song\t#{original_song.title}\thttps://youtube.example/import\t\t\t\t\t",
        "#{SecureRandom.uuid}\tDAM\tMissing\tMissing\t#{original_song.title}\t\t\t\t\t\t",
        "#{song.id}\tDAM\tImport Song\tImport Song\t\t\t\t\t\t"
      ].join("\n"))
      upload = Rack::Test::UploadedFile.new(path, 'text/tab-separated-values')
      resource = ResourceRegistry.fetch(:song)
      operation = resource.operations.find { |item| item.key == 'import_songs_with_original_songs' }
      progress_id = SecureRandom.uuid

      result = OperationRunner.new(
        resource:,
        operation:,
        record: nil,
        params: { operation_fields: { tsv_file: upload }, operation_progress_id: progress_id },
        scope: Song.all
      ).run

      assert_equal 'インポートが完了しました。更新件数: 1件、スキップ件数: 2件', result.message
      assert_includes OperationProgress.read(progress_id)[:detail], '配信曲 更新1件'
      assert_equal [original_song], song.reload.original_songs.to_a
      assert_equal 'https://youtube.example/import', song.youtube_url
    ensure
      File.delete(path) if path && File.exist?(path)
    end

    test 'rejects non tsv import uploads' do
      path = Rails.root.join('tmp', "operation_runner_import_#{SecureRandom.hex(8)}.txt")
      File.write(path, 'not tsv')
      upload = Rack::Test::UploadedFile.new(path, 'application/octet-stream')
      resource = ResourceRegistry.fetch(:song)
      operation = resource.operations.find { |item| item.key == 'import_songs_with_original_songs' }
      runner = OperationRunner.new(
        resource:,
        operation:,
        record: nil,
        params: { operation_fields: { tsv_file: upload }, operation_progress_id: SecureRandom.uuid },
        scope: Song.all
      )

      assert_raises(OperationRunner::InputError) { runner.run }
    ensure
      File.delete(path) if path && File.exist?(path)
    end
  end
end
