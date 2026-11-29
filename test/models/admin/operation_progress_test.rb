require 'test_helper'

module Admin
  class OperationProgressTest < ActiveSupport::TestCase
    test 'validates progress ids conservatively' do
      assert OperationProgress.valid_id?(SecureRandom.uuid)
      assert_not OperationProgress.valid_id?('invalid')
      assert_not OperationProgress.valid_id?(nil)
    end

    test 'returns pending payload for missing or invalid ids' do
      invalid = OperationProgress.read('invalid')
      missing = OperationProgress.read(SecureRandom.uuid)

      assert_equal 'pending', invalid[:state]
      assert_equal '待機中', missing[:status]
      assert_equal 0, missing[:percentage]
    end

    test 'distinguishes known progress ids from unknown ids' do
      id = SecureRandom.uuid

      assert_not OperationProgress.known?(id)
      assert_equal 'unknown', OperationProgress.unknown_payload[:state]

      OperationProgress.enqueue!(id, label: '待機しています')

      assert OperationProgress.known?(id)
    end

    test 'persists queued running updated completed and failed states' do
      id = SecureRandom.uuid

      OperationProgress.enqueue!(id, label: '待機しています')
      assert_equal 'queued', OperationProgress.read(id)[:state]

      OperationProgress.start!(id, label: '開始しました')
      assert_equal 'running', OperationProgress.read(id)[:state]

      OperationProgress.update!(id, percentage: 200, current: 3, total: 4, detail: '進行中')
      updated = OperationProgress.read(id)
      assert_equal 100, updated[:percentage]
      assert_equal 3, updated[:current]
      assert_equal 4, updated[:total]
      assert_equal '進行中', updated[:detail]

      OperationProgress.complete!(id, label: '完了しました', detail: '変更なし')
      completed = OperationProgress.read(id)
      assert_equal 'completed', completed[:state]
      assert_equal '変更なし', completed[:detail]

      OperationProgress.fail!(id, message: 'connection failed')
      failed = OperationProgress.read(id)
      assert_equal 'failed', failed[:state]
      assert_equal 'ネットワーク接続に失敗しました。接続状況を確認してから再実行してください。', failed[:detail]
    end

    test 'ignores invalid ids without creating records' do
      assert_no_difference -> { OperationProgress::Record.count } do
        OperationProgress.start!('invalid', label: '開始')
        OperationProgress.update!('invalid', percentage: 50)
        OperationProgress.complete!('invalid', label: '完了')
        OperationProgress.fail!('invalid', message: '失敗')
      end
    end

    test 'prunes old persisted and cached progress records' do
      old_id = SecureRandom.uuid
      fresh_id = SecureRandom.uuid
      threshold = 1.day.ago

      OperationProgress.start!(old_id, label: '古い処理')
      OperationProgress.start!(fresh_id, label: '新しい処理')
      OperationProgress::Record.find(old_id).update!(updated_at: 2.days.ago)
      OperationProgress.send(:memory_store)[old_id] = OperationProgress.send(:memory_store)[old_id].merge(updated_at: 2.days.ago.iso8601)

      assert_equal 1, OperationProgress.prune_older_than!(threshold)

      assert_not OperationProgress::Record.exists?(old_id)
      assert OperationProgress::Record.exists?(fresh_id)
      assert_equal 'pending', OperationProgress.read(old_id)[:state]
      assert_equal 'running', OperationProgress.read(fresh_id)[:state]
    end

    test 'pruning keeps the latest run of each operation as the previous result' do
      latest_old_id = SecureRandom.uuid
      older_id = SecureRandom.uuid
      OperationProgress.start!(older_id, label: '古い実行', operation_key: 'song:export_songs')
      OperationProgress.start!(latest_old_id, label: '最新の実行', operation_key: 'song:export_songs')
      OperationProgress::Record.find(older_id).update!(created_at: 100.days.ago, updated_at: 100.days.ago)
      OperationProgress::Record.find(latest_old_id).update!(created_at: 95.days.ago, updated_at: 95.days.ago)

      assert_equal 1, OperationProgress.prune_older_than!(OperationProgress::RETENTION.ago)

      assert_not OperationProgress::Record.exists?(older_id)
      assert OperationProgress::Record.exists?(latest_old_id)
    end

    test 'keeps the operation key and records the finish time and change counts' do
      id = SecureRandom.uuid
      OperationProgress.enqueue!(id, label: '待機', operation_key: 'song:fetch_dam_songs')
      OperationProgress.start!(id, label: '開始')
      OperationProgress.update!(id, percentage: 40)

      OperationProgress.complete!(id, label: '完了しました', result: { created_count: 3, updated_count: 1, deleted_count: 0 })

      record = OperationProgress::Record.find(id)

      assert_equal 'song:fetch_dam_songs', record.operation_key
      assert_equal 'completed', record.state
      assert_not_nil record.finished_at
      assert_equal({ 'created_count' => 3, 'updated_count' => 1, 'deleted_count' => 0 }, record.result)
    end

    test 'completes as partial when some records failed' do
      id = SecureRandom.uuid
      OperationProgress.start!(id, label: '開始')
      OperationProgress.update!(id, failure_summary: { failed_count: 2, stopped: false, failures: [{ record: 'a', error: '取得失敗' }] })
      OperationProgress.update!(id, failure_summary: { failed_count: 1, stopped: false, failures: [{ record: 'b', error: '取得失敗' }] })

      OperationProgress.complete!(id, label: '完了しました')

      payload = OperationProgress.read(id)

      assert_equal 'partial', payload[:state]
      assert_equal '一部失敗', payload[:status]
      assert_equal 3, payload.dig(:result, 'failed_count')
      assert_equal %w[a b], payload.dig(:result, 'failures').pluck('record')
    end

    test 'completes as failed when consecutive failures stopped the run' do
      id = SecureRandom.uuid
      OperationProgress.start!(id, label: '開始')
      OperationProgress.update!(id, failure_summary: { failed_count: 5, stopped: true, failures: [] })

      OperationProgress.complete!(id, label: '完了しました')

      assert_equal 'failed', OperationProgress.read(id)[:state]
      assert_equal '打ち切り', OperationProgress.read(id)[:status]
    end

    # 全体更新の親の行: 割合を書くレーンが読んだあとに、もう片方のレーンが手順の記録を書いても、古い記録で戻さない
    test 'an update writes only its own columns and keeps a detail written after the read' do
      id = SecureRandom.uuid
      OperationProgress.start!(id, label: '全体更新')
      stale = OperationProgress.read(id)
      OperationProgress::Record.find(id).update!(detail: '{"steps":[{"status":"completed"}]}')

      read = OperationProgress.method(:read)
      OperationProgress.define_singleton_method(:read) { |_id| stale }
      begin
        OperationProgress.update!(id, percentage: 50, current: 1, total: 2)
      ensure
        OperationProgress.define_singleton_method(:read, read)
      end

      record = OperationProgress::Record.find(id)
      assert_equal '{"steps":[{"status":"completed"}]}', record.detail
      assert_equal [50, 1, 2], [record.percentage, record.current, record.total]
    end

    test 'failures recorded while running are not overwritten by later progress updates' do
      id = SecureRandom.uuid
      OperationProgress.start!(id, label: '開始')
      OperationProgress.update!(id, failure_summary: { failed_count: 1, stopped: false, failures: [] })
      OperationProgress.update!(id, percentage: 90, detail: '処理済み: 9/10件')

      assert_equal 1, OperationProgress::Record.find(id).result['failed_count']
    end
  end
end
