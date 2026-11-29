require 'test_helper'

module Admin
  class RunProgressTest < ActiveSupport::TestCase
    test 'lanes tell which step each lane is on' do
      progress = RunProgress.new('run-1', payload(
                                            state: 'running', label: '全体更新を実行しています',
                                            steps: [
                                              step('music_post', 'うたスキ', '一覧を取得', 'completed'),
                                              step('music_post', 'うたスキ', '配信曲へ登録', 'completed'),
                                              step('joysound', 'JOYSOUND', '候補一覧を取得', 'completed'),
                                              step('joysound', 'JOYSOUND', '配信曲へ登録', 'running'),
                                              step('dam', 'DAM', '候補一覧を取得', 'pending'),
                                              step('dam', 'DAM', '配信曲へ登録', 'pending')
                                            ]
                                          ))

      music_post, joysound, dam = progress.lanes

      assert_equal ['completed', nil, 2], [music_post.state, music_post.number, music_post.done]
      assert_equal ['running', 2, '配信曲へ登録', 'JOYSOUND'], [joysound.state, joysound.number, joysound.step_label, joysound.karaoke_type]
      assert_equal ['pending', 1, '候補一覧を取得'], [dam.state, dam.number, dam.step_label]
      assert_equal '全体更新を実行しています。うたスキは完了、JOYSOUNDは手順2/2、DAMは手順1/2', progress.announcement
      assert progress.active?
    end

    test 'a failed step marks its lane as failed and stays as the current step' do
      progress = RunProgress.new('run-1', payload(state: 'failed', label: '処理中にエラーが発生しました', steps: [
                                                    step('dam', 'DAM', '候補一覧を取得', 'completed'),
                                                    step('dam', 'DAM', '配信曲へ登録', 'failed')
                                                  ]))

      lane = progress.lanes.first

      assert_equal ['failed', 2], [lane.state, lane.number]
      assert_not progress.active?
      # 終わったら、%や手順ではなく結果の 1 文を読み上げる
      assert_equal '処理中にエラーが発生しました', progress.announcement
    end

    test 'a workflow does not show its step record as the detail text' do
      workflow_payload = payload(state: 'running', label: '全体更新を実行しています', steps: [step('dam', 'DAM', '候補一覧を取得', 'running')])
      # フローの進捗は、detail の列に手順の記録（JSON）を持っている
      workflow = RunProgress.new('run-1', workflow_payload.merge(detail: { workflow_key: 'full', steps: [] }.to_json))
      operation = RunProgress.new('run-2', { state: 'completed', label: '完了しました', percentage: 100, detail: 'DB変更: 追加1件' })

      assert_nil workflow.detail
      assert_equal 'DB変更: 追加1件', operation.detail
    end

    test 'an unknown run has no lanes and is not active' do
      progress = RunProgress.unknown('missing')

      assert_equal 'unknown', progress.state
      assert_empty progress.lanes
      assert_not progress.active?
    end

    private

    def payload(state:, label:, steps:)
      { state:, label:, percentage: 40, workflow: { workflow_key: 'full', steps: } }
    end

    def step(branch_key, branch_label, label, status)
      { branch_key:, branch_label:, label:, status: }
    end
  end
end
