require 'test_helper'

module Admin
  class OperationHistoryTest < ActiveSupport::TestCase
    test 'latest_runs returns the newest run of each operation in one query' do
      old_id = create_run('song:export_songs', state: 'completed', created_at: 3.days.ago)
      new_id = create_run('song:export_songs', state: 'failed', created_at: 1.day.ago)
      other_id = create_run('song:fetch_dam_songs', state: 'completed', created_at: 2.days.ago)

      runs = nil
      statements = capture_sql_statements { runs = OperationHistory.latest_runs(%w[song:export_songs song:fetch_dam_songs]) }

      assert_equal 1, statements.size
      assert_equal new_id, runs['song:export_songs'].id
      assert_equal other_id, runs['song:fetch_dam_songs'].id
      assert_not_equal old_id, runs['song:export_songs'].id
      assert_not runs['song:export_songs'].succeeded?
    end

    test 'lanes pick the latest result and the latest success from full and single-lane runs' do
      create_run('workflow:full', state: 'completed', created_at: 20.days.ago, lanes: { 'dam' => lane('completed'), 'joysound' => lane('completed') })
      create_run('workflow:dam', state: 'failed', created_at: 2.days.ago, lanes: { 'dam' => lane('failed') })
      create_run('workflow:joysound', state: 'running', created_at: 1.hour.ago, lanes: {})

      lanes = OperationHistory.lanes

      assert_equal 'failed', lanes.dig('dam', :last).state
      assert_equal 'completed', lanes.dig('dam', :last_success).state
      assert_equal 'completed', lanes.dig('joysound', :last).state
      assert_nil lanes.dig('music_post', :last)
    end

    test 'active_workflow_run ignores stale rows left behind' do
      create_run('workflow:full', state: 'running', created_at: 1.day.ago, updated_at: 1.day.ago)

      assert_nil OperationHistory.active_workflow_run

      active_id = create_run('workflow:dam', state: 'running', created_at: 1.minute.ago)

      assert_equal active_id, OperationHistory.active_workflow_run.id
    end

    private

    def create_run(operation_key, state:, created_at:, updated_at: created_at, lanes: nil)
      OperationProgress::Record.create!(
        operation_key:, state:, status: state, label: operation_key, percentage: 0,
        result: lanes ? { 'lanes' => lanes } : {},
        created_at:, updated_at:, finished_at: state.in?(OperationProgress::FINISHED_STATES) ? created_at : nil
      ).id
    end

    def lane(state)
      { 'state' => state, 'finished_at' => Time.current.iso8601, 'created_count' => 1, 'failed_count' => 0, 'failed_steps' => [] }
    end
  end
end
