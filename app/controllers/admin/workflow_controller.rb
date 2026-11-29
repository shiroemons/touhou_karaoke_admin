module Admin
  class WorkflowController < BaseController
    def index
      @board = WorkflowBoard.new(update_status: admin_update_status, counter: admin_metric_counter, helpers:)
    end

    # 更新は 1 画面にまとめた。以前の「フローごとの画面」へのリンクやブックマークは、更新画面へ送る
    def show
      redirect_to admin_workflow_path
    end

    def run
      workflow = requested_workflow

      if (active_run = WorkflowRunProgress.active_conflict_for(workflow))
        redirect_to admin_workflow_path, status: :see_other,
                                         alert: "#{running_workflow_label(active_run)}を実行中のため、新しい実行は開始しませんでした。"
        return
      end

      progress_id = SecureRandom.uuid

      WorkflowRunProgress.create!(progress_id, workflow:)
      WorkflowRunJob.perform_later(workflow_key: workflow.key, progress_id:, actor_name: current_user.name)

      redirect_to admin_workflow_path, status: :see_other, notice: "#{workflow.label}を開始しました。"
    end

    # 画面の読み直し（Turbo Frame）に、進捗の部分 HTML を返す。知らない実行は「状態不明」として返し、読み直しを止める
    def progress
      requested_workflow
      run_id = params[:run_id]
      progress = OperationProgress.known?(run_id) ? RunProgress.new(run_id, WorkflowRunProgress.read(run_id)) : RunProgress.unknown(run_id)

      render partial: 'admin/ui/progress_frame', locals: { progress: }
    end

    private

    def requested_workflow
      WorkflowDefinition.all[params[:workflow_key]] || raise(ActionController::RoutingError, 'Not Found')
    end

    def running_workflow_label(record)
      WorkflowRunProgress.read(record.id).dig(:workflow, :workflow_label)
    end
  end
end
