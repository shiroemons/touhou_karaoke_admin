require 'test_helper'

module Admin
  class NextActionsTest < ActiveSupport::TestCase
    NOW = Time.zone.parse('2026-11-29 12:00')

    class FakeCounter
      def initialize(counts)
        @counts = counts
      end

      def count(key)
        @counts.fetch(key, 0)
      end
    end

    class PathHelpers
      include Rails.application.routes.url_helpers
      include Admin::ResourcePathHelper
    end

    test 'the first matching rule wins, in the fixed order' do
      everything = { original_missing: 3, circle_missing: 2, orphan_artists: 1 }
      failed_lanes = lanes('dam' => entry('failed', 1.day, success_ago: 20.days))
      run = OperationHistory::Run.new(
        id: 'run-1', operation_key: 'workflow:dam', state: 'running', status: 'running', label: 'DAM',
        percentage: 45, result: {}, created_at: NOW, finished_at: nil
      )

      assert_equal :running, next_action(counts: everything, lanes: failed_lanes, active_run: run).key
      assert_equal :failed, next_action(counts: everything, lanes: failed_lanes).key
      assert_equal :stale, next_action(counts: everything, lanes: lanes('joysound' => entry('completed', 20.days))).key
      assert_equal :original_missing, next_action(counts: everything).key
      assert_equal :circle_missing, next_action(counts: everything.except(:original_missing)).key
      assert_equal :cleanup, next_action(counts: { orphan_artists: 1 }).key
      assert_equal :none, next_action(counts: {}).key
    end

    test 'running links to the progress of that run' do
      run = OperationHistory::Run.new(
        id: 'run-1', operation_key: 'workflow:dam', state: 'running', status: 'running', label: 'DAM',
        percentage: 45, result: {}, created_at: NOW, finished_at: nil
      )

      action = next_action(active_run: run)

      assert_equal 'DAMを実行中です（45%）', action.message
      assert_equal PathHelpers.new.admin_workflow_path, action.path
    end

    test 'when some lanes are stale it names them, keeping dated and unrecorded lanes apart' do
      assert_equal 'JOYSOUND・DAMの前回の更新から 20 日たっています',
                   stale_message('joysound' => entry('completed', 20.days), 'dam' => entry('completed', 16.days))
      assert_equal 'JOYSOUND・DAMは更新の記録がありません',
                   stale_message('joysound' => no_record, 'dam' => no_record)
      assert_equal 'JOYSOUNDの前回の更新から 20 日たっています。DAMは更新の記録がありません',
                   stale_message('joysound' => entry('completed', 20.days), 'dam' => no_record)
    end

    test 'when every lane is stale it asks for the full update' do
      assert_equal '全体更新を実行しましょう（まだ記録がありません）',
                   stale_message('music_post' => no_record, 'joysound' => no_record, 'dam' => no_record)
      assert_equal '全体更新を実行しましょう（前回の更新から 30 日）',
                   stale_message('music_post' => entry('completed', 15.days), 'joysound' => entry('completed', 30.days), 'dam' => entry('completed', 20.days))
      assert_equal '全体更新を実行しましょう（前回の更新から 20 日、うたスキは記録なし）',
                   stale_message('music_post' => no_record, 'joysound' => entry('completed', 20.days), 'dam' => entry('completed', 20.days))
    end

    test 'update actions all lead to the update screen' do
      %w[failed completed].each do |state|
        action = next_action(lanes: lanes('dam' => entry(state, 20.days)))

        assert_equal '更新画面へ', action.button
        assert_equal PathHelpers.new.admin_workflow_path, action.path
      end
    end

    test 'original linking is a PC-only primary action and cleanup stays quiet' do
      original = next_action(counts: { original_missing: 1234 })
      cleanup = next_action(counts: { orphan_artists: 2, empty_circles: 1 })

      assert_equal PathHelpers.new.admin_songs_path(filters: { original_link: 'missing' }), original.mobile_path
      assert_not original.quiet
      assert_equal '原曲の紐付け待ちが 1,234 曲あります', original.message
      assert cleanup.quiet
      assert_equal '掃除候補があります（孤立アーティスト 2・空のサークル 1）', cleanup.message
      assert_equal '孤立アーティストを見る', cleanup.button
      assert_equal '空のサークルを見る', next_action(counts: { empty_circles: 1 }).button
    end

    test 'unregistered candidates never become the next action' do
      action = next_action(counts: { unregistered_dam_songs: 10, unregistered_music_posts: 5 })

      assert_equal :none, action.key
      assert_nil action.path
    end

    private

    def next_action(counts: {}, lanes: self.lanes, active_run: nil)
      update_status = UpdateStatus.new(active_run:, full_run: nil, lanes:, now: NOW)
      NextActions.new(update_status:, counter: FakeCounter.new(counts), helpers: PathHelpers.new).call
    end

    def stale_message(overrides)
      action = next_action(lanes: lanes(overrides))
      assert_equal :stale, action.key
      action.message
    end

    def no_record
      { last: nil, last_success: nil }
    end

    def lanes(overrides = {})
      OperationHistory::LANE_KEYS.index_with { |key| overrides.fetch(key) { entry('completed', 1.day) } }
    end

    def entry(state, ago, success_ago: nil)
      last = lane(state, NOW - ago)
      success = state.in?(OperationProgress::SUCCEEDED_STATES) ? last : (lane('completed', NOW - success_ago) if success_ago)
      { last:, last_success: success }
    end

    def lane(state, finished_at)
      OperationHistory::Lane.new(
        key: 'dam', state:, finished_at:, created_count: 0, updated_count: 0, deleted_count: 0,
        failed_count: 0, failed_steps: [], error: nil, run_id: SecureRandom.uuid
      )
    end
  end
end
