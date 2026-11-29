module Admin
  class ResourcesController < BaseController
    include IndexReturn

    class_attribute :resource_key

    before_action :set_resource
    before_action :set_record, only: %i[show edit update destroy operation operation_progress]

    # 結果の Turbo Frame だけを読み直すときは、外枠もメニューの件数も描かない。
    # ただし枠の移動は履歴に積む（ページとして読まれる）ので、本体と同じ <head> を持つ薄いレイアウトで包む（layouts/admin_next_frame）
    def index
      authorize model
      scope = policy_scope(model)
      @list = RecordList.new(resource: @resource, query: resource_index_query(scope), scope:, counter: admin_metric_counter)
      remember_index_query(@resource)
      return render 'admin/records/results_frame', layout: 'admin_next_frame' if turbo_frame_request?

      render 'admin/records/index'
    end

    def show
      authorize @record
      @change_logs = ChangeLog.recent_for_record(@resource.key.to_s, @record)
      render 'admin/records/show'
    end

    def new
      @record = model.new
      authorize @record
      render 'admin/records/new'
    end

    def edit
      authorize @record
      render 'admin/records/edit'
    end

    def create
      @record = model.new(resource_params)
      authorize @record

      if @record.save
        ChangeLog.record_create!(resource: @resource, record: @record, actor_name: current_user.name)
        redirect_to admin_resource_path(@resource, @record), notice: I18n.t('admin.created', resource: @resource.label)
      else
        render 'admin/records/new', status: :unprocessable_content
      end
    end

    def update
      authorize @record

      if @record.update(resource_params)
        ChangeLog.record_update!(resource: @resource, record: @record, actor_name: current_user.name)
        redirect_to admin_resource_path(@resource, @record), notice: I18n.t('admin.updated', resource: @resource.label)
      else
        render 'admin/records/edit', status: :unprocessable_content
      end
    end

    def destroy
      authorize @record
      @record.destroy!
      ChangeLog.record_destroy!(resource: @resource, record: @record, actor_name: current_user.name)
      redirect_to admin_index_return_path(@resource), status: :see_other, notice: I18n.t('admin.destroyed', resource: @resource.label)
    end

    def operation
      @operation = find_operation
      authorize_operation!

      if request.get? || request.head?
        prepare_operation_page
        render 'admin/records/operation'
        return
      end

      if @operation.async
        progress_id = operation_progress_id
        message = "#{@operation.label}のバックグラウンド処理を開始しました。"
        OperationProgress.enqueue!(progress_id, label: "#{@operation.label}を開始待ちです")
        OperationJob.perform_later(
          resource_key: @resource.key.to_s,
          operation_key: @operation.key,
          record_id: @record&.id,
          actor_name: current_user.name,
          params: operation_job_params(progress_id)
        )

        # 操作ページに戻り、その実行の進捗を出す
        redirect_to admin_operation_path(@resource, @record, @operation.key, operation_progress_id: progress_id), status: :see_other, notice: message
        return
      end

      result = OperationRunner.new(resource: @resource, operation: @operation, record: @record, params:, scope: operation_scope).run

      if result.download_data.present?
        send_data result.download_data,
                  filename: result.download_filename,
                  type: result.download_content_type,
                  disposition: :attachment
        return
      end

      redirect_back_or_to admin_resources_path(@resource), notice: result.message
    rescue OperationRunner::InputError, ArgumentError => e
      redirect_back_or_to admin_resources_path(@resource), alert: flash_text(Admin::ErrorMessage.user_facing(e.message, preserve_unknown: true))
    rescue StandardError => e
      Rails.logger.error(e)
      redirect_back_or_to admin_resources_path(@resource), alert: flash_text(Admin::ErrorMessage.user_facing(e.message))
    end

    # 進捗の部分 HTML。操作ページの Turbo Frame が読み直す。知らない実行は「状態不明」として返し、読み直しを止める
    def operation_progress
      @operation = find_operation
      authorize_operation!
      progress_id = scalar_param(:operation_progress_id)
      progress = OperationProgress.known?(progress_id) ? RunProgress.new(progress_id, OperationProgress.read(progress_id)) : RunProgress.unknown(progress_id.to_s)

      render partial: 'admin/ui/progress_frame', locals: { progress: }
    rescue ArgumentError
      # 知らない操作（デプロイで名前が変わったなど）も状態不明として返す。500 を返すと、開いたままの画面が読み直しを続ける
      render partial: 'admin/ui/progress_frame', locals: { progress: RunProgress.unknown(scalar_param(:operation_progress_id).to_s) }
    end

    private

    # 操作ページ。実行した直後はその進捗を、一覧の条件で絞る操作は対象の条件と件数を出す
    def prepare_operation_page
      progress_id = scalar_param(:operation_progress_id)
      @operation_progress = RunProgress.new(progress_id, OperationProgress.read(progress_id)) if OperationProgress.known?(progress_id)
      return unless @operation.selection == :list

      # 一覧に残した条件を、件数と条件の文で見せる（一覧で打った直後に開くと 1 つ前の条件のことがあるので、中身を出す）
      scope = policy_scope(model)
      query = resource_index_query(scope, ActionController::Parameters.new(stored_index_params(@resource).slice('q', 'filters', 'sort', 'direction')))
      # 並びも渡す（書き出しの行の並びを、一覧で見ていた並びにそろえる）。並べられない列の名前は捨てる
      sort, direction = query.sort
      @list_params = { 'q' => query.search_query, 'filters' => query.active_filters.presence, 'sort' => sort&.to_s, 'direction' => direction&.to_s }.compact
      @target_count = query.filtered_count
      @target_conditions = RecordList.new(resource: @resource, query:, scope:, counter: nil).condition_labels
    end

    def set_resource
      @resource = ResourceRegistry.fetch(resource_key || params[:resource])
    end

    def model
      @resource.model
    end

    def set_record
      id = scalar_param(:id)
      @record = record_lookup_scope.find(id) if id.present?
    end

    def record_lookup_scope
      return model unless action_name == 'show'

      apply_includes(model)
    end

    def resource_params
      params.expect(@resource.param_key => @resource.strong_parameters)
    end

    def apply_includes(scope)
      return scope if @resource.includes.blank?

      scope.includes(*@resource.includes)
    end

    # 知らない名前も、範囲の外の番号も ArgumentError にそろえる（呼ぶ側は ArgumentError だけを「見つからない」として扱う）
    def find_operation
      operation_identifier = scalar_param(:operation).to_s
      not_found = -> { raise ArgumentError, '指定されたアクションは見つかりません。' }
      return @resource.operations.fetch(operation_identifier.to_i) { not_found.call } if operation_identifier.match?(/\A\d+\z/)

      @resource.operations.find { |operation| operation.key == operation_identifier || operation.action_key == operation_identifier } || not_found.call
    end

    def operation_progress_id
      id = scalar_param(:operation_progress_id)
      OperationProgress.valid_id?(id) ? id : SecureRandom.uuid
    end

    def operation_job_params(progress_id)
      permitted = params.permit(:operation, :operation_progress_id, operation_fields: operation_field_param_keys)
      permitted.to_h.merge('operation_progress_id' => progress_id)
    end

    def operation_field_param_keys
      @operation.inputs.reject { |input| input[:type] == :file }.pluck(:name)
    end

    # 一覧と同じ検索・絞り込み・並びで、操作の対象を決める
    def operation_scope
      resource_index_query(policy_scope(model)).ordered_scope
    end

    def resource_index_query(scope, query_params = params)
      ResourceIndexQuery.new(resource: @resource, params: query_params, scope:, list: @resource.list)
    end

    def authorize_operation!
      policy = policy(@record || model)
      allowed = if policy.respond_to?(:act_on?)
                  policy.act_on?
                elsif policy.respond_to?(:reorder?)
                  policy.reorder?
                else
                  false
                end
      raise Pundit::NotAuthorizedError unless allowed
    end
  end
end
