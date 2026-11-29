require 'test_helper'

module Admin
  class UpdateStatusTest < ActiveSupport::TestCase
    NOW = Time.zone.parse('2026-11-29 12:00')

    test 'mark shows one state, preferring running over failed over stale' do
      failed = lanes('dam' => entry('failed', 1.day, success_ago: 2.days))
      stale = lanes('dam' => entry('completed', 15.days))

      assert_equal :running, status(lanes: failed, active_run: Object.new).mark
      assert_equal :failed, status(lanes: failed).mark
      assert_equal :stale, status(lanes: stale).mark
      assert_nil status(lanes: lanes).mark
    end

    test 'a partial run is not a failure' do
      update_status = status(lanes: lanes('dam' => entry('partial', 1.day)))

      assert_empty update_status.failed_lane_keys
      assert_nil update_status.mark
    end

    test 'a lane is stale without a success or once 14 days have passed since it' do
      update_status = status(lanes: lanes(
        'music_post' => { last: nil, last_success: nil },
        'joysound' => entry('completed', 14.days),
        'dam' => entry('completed', 14.days - 1.minute)
      ))

      assert_equal %w[music_post joysound], update_status.stale_lane_keys
    end

    test 'a running row that stopped updating is abandoned' do
      run = OperationHistory::Run.new(
        id: 'stuck', operation_key: 'workflow:full', state: 'running', status: 'running', label: '全体更新',
        percentage: 30, result: {}, created_at: NOW - 3.hours, finished_at: nil
      )

      assert status(lanes:).abandoned?(run)
      assert_not status(lanes:, active_run: run).abandoned?(run)
      # 中断は ✕ で見せ、本当に実行中のものはそのまま
      assert_equal %w[failed 中断], status(lanes:).display_state(run)
      assert_equal ['running', nil], status(lanes:, active_run: run).display_state(run)
    end

    test 'values are read only when asked for' do
      update_status = UpdateStatus.new(now: NOW, lanes:)

      statements = capture_sql_statements { update_status.mark }

      assert_equal 1, statements.size, statements.join("\n")
    end

    test 'a failed lane stays stale until its last success is recent enough' do
      update_status = status(lanes: lanes('dam' => entry('failed', 1.day, success_ago: 20.days)))

      assert_equal %w[dam], update_status.failed_lane_keys
      assert_equal %w[dam], update_status.stale_lane_keys
    end

    test 'days_ago counts whole days' do
      update_status = status(lanes:)

      assert_equal 2, update_status.days_ago(NOW - 2.days - 23.hours)
      assert_nil update_status.days_ago(nil)
    end

    private

    def status(lanes:, active_run: nil)
      UpdateStatus.new(active_run:, full_run: nil, lanes:, now: NOW)
    end

    # 指定しなかったレーンは、昨日成功したことにする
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
