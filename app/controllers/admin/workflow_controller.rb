module Admin
  class WorkflowController < BaseController
    layout 'admin_next'

    def index
      @board = WorkflowBoard.new(update_status: admin_update_status, counter: admin_metric_counter, helpers:)
    end

    # 更新は 1 画面にまとめた。以前の「フローごとの画面」へのリンクやブックマークは、更新画面へ送る
    def show
      redirect_to admin_workflow_path
    end

    def run
      workflow = requested_workflow

      if (active_run = active_workflow_run_for(workflow))
        respond_to do |format|
          format.json { render json: active_run.merge(message: '既に自動実行中です。'), status: :conflict }
          format.html do
            redirect_to admin_workflow_path, status: :see_other,
                                             alert: "#{active_run[:workflow_label]}を実行中のため、新しい実行は開始しませんでした。"
          end
        end
        return
      end

      progress_id = SecureRandom.uuid

      WorkflowRunProgress.create!(progress_id, workflow:)
      WorkflowRunJob.perform_later(workflow_key: workflow.key, progress_id:, actor_name: current_user.name)

      respond_to do |format|
        format.json { render json: WorkflowRunProgress.read(progress_id), status: :accepted }
        format.html { redirect_to admin_workflow_path, status: :see_other, notice: "#{workflow.label}を開始しました。" }
      end
    end

    # 新しい画面は進捗の部分 HTML（Turbo Frame）を、ほかは JSON を受け取る
    def progress
      requested_workflow
      run_id = params[:run_id]
      known = OperationProgress.known?(run_id)

      respond_to do |format|
        format.html do
          progress = known ? RunProgress.new(run_id, WorkflowRunProgress.read(run_id)) : RunProgress.unknown(run_id)
          render partial: 'admin/ui/progress_frame', locals: { progress: }
        end
        format.json do
          if known
            render json: WorkflowRunProgress.read(run_id)
          else
            render json: OperationProgress.unknown_payload, status: :not_found
          end
        end
      end
    end

    private

    def requested_workflow
      WorkflowDefinition.all[params[:workflow_key]] || raise(ActionController::RoutingError, 'Not Found')
    end

    def active_workflow_run_for(workflow)
      record = WorkflowRunProgress.active_conflict_for(workflow)
      return unless record

      payload = WorkflowRunProgress.read(record.id)
      {
        id: record.id,
        workflow_key: payload.dig(:workflow, :workflow_key),
        workflow_label: payload.dig(:workflow, :workflow_label),
        state: payload[:state],
        status: payload[:status],
        label: payload[:label],
        percentage: payload[:percentage],
        updated_at: payload[:updated_at]
      }
    end
  end
end
