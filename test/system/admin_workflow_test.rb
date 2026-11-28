require 'application_system_test_case'

# 更新画面のスモーク：実行 → 確認ダイアログ → 進捗 → 終わったら結果。ジョブはテストでは積むだけで、外部サイトへはアクセスしない
class AdminWorkflowTest < ApplicationSystemTestCase
  test 'the full update asks first, then follows the progress until it ends' do
    visit admin_workflow_path

    click_on '全体更新を実行'
    within('dialog#admin-confirm') do
      assert_text '全体更新を実行しますか？'
      # 安全側のキャンセルにフォーカスがある
      assert_equal 'cancel', page.evaluate_script('document.activeElement.value')
      click_on 'キャンセル'
    end
    assert_no_selector 'dialog#admin-confirm[open]'
    assert_equal 0, enqueued_jobs.size

    click_on '全体更新を実行'
    within('dialog#admin-confirm') { click_on '実行する' }

    assert_text '全体更新を開始しました。'
    assert_selector '[data-admin-workflow-progress] [data-admin-progress="queued"]'
    assert_equal 1, enqueued_jobs.size

    run_id = Admin::OperationHistory.active_workflow_run.id
    Admin::OperationProgress::Record.find(run_id).update!(state: 'completed', status: '完了', label: '全体更新が完了しました', percentage: 100, finished_at: Time.current)

    # 読み直しで完了を受け取ったら、画面全体を読み直して前回の結果を出す
    using_wait_time(10) do
      assert_no_selector '[data-admin-workflow-progress]'
      assert_selector '[data-admin-workflow-full-last] [data-admin-status="completed"]'
    end
  end

  test 'lane steps open and close' do
    visit admin_workflow_path

    within('[data-admin-workflow-lane="dam"]') do
      assert_no_text 'DAM候補一覧を取得'
      find('summary', text: '手順（3）').click
      assert_text 'DAM候補一覧を取得'
    end
  end

  private

  def enqueued_jobs
    ActiveJob::Base.queue_adapter.enqueued_jobs
  end
end
