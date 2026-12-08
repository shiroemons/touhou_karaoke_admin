module Admin
  class OperationRunner
    class InputError < StandardError; end

    Result = Data.define(:message, :download_data, :download_filename, :download_content_type, :metadata)

    # karaoke_type は、増減を数える種別（OperationChangeSummary を参照）。渡さなければ全部の種別を数える。
    # actor_name は、変更の履歴に残す名前（渡さなければ system）
    def initialize(resource:, operation:, record:, params:, scope:, karaoke_type: nil, actor_name: nil) # rubocop:disable Metrics/ParameterLists
      @resource = resource
      @operation = operation
      @record = record
      @params = params
      @scope = scope
      @karaoke_type = karaoke_type
      @actor_name = actor_name
      @progress_id = params[:operation_progress_id]
    end

    def run
      started_at = Time.current
      change_summary = OperationChangeSummary.new(karaoke_type: @karaoke_type)
      change_baseline = change_summary.snapshot
      OperationProgress.start!(progress_id, label: operation.label, operation_key: "#{@resource.key}:#{operation.key}")
      result = operation.handler.blank? ? run_method_operation : run_handler_operation
      detail = [checked_count_text, change_summary.summarize(baseline: change_baseline, started_at:)].compact.join('、')
      change_metadata = change_summary.metadata(baseline: change_baseline, started_at:)
      metadata = result.metadata.merge(change_summary: change_metadata)

      OperationProgress.complete!(
        progress_id,
        label: result.message.presence || '処理が完了しました',
        detail:,
        result: change_metadata.slice(:created_count, :updated_count, :deleted_count)
      )
      result.with(metadata:)
    rescue StandardError => e
      OperationProgress.fail!(progress_id, message: e.message)
      raise
    end

    private

    attr_reader :operation, :record, :params, :scope, :progress_id

    def run_method_operation
      target = record || operation_target
      operation_method = target.method(operation.method_name)
      if operation_method.parameters.any? { |type, name| type == :key && name == :progress }
        target.public_send(operation.method_name, progress: method_progress)
      else
        target.public_send(operation.method_name)
      end
      message("#{operation.label}を実行しました。")
    end

    def run_handler_operation
      target = handler_operation_target
      handler_method = target.method(operation.handler)
      if handler_method.parameters.any? { |type, name| type == :key && name == :progress }
        target.public_send(operation.handler, progress: method_progress)
      else
        target.public_send(operation.handler)
      end
    end

    def handler_operation_target
      handler_registry.resolve(operation.handler) || self
    end

    def handler_registry
      @handler_registry ||= Operations::HandlerRegistry.new(params:, scope:, actor_name: @actor_name)
    end

    # checked_count は、一覧の取得で確認した件数。「変更なし」が、全部見たうえでの結果だと分かるように結果に添える
    def method_progress
      lambda do |checked_count: nil, **attributes|
        @checked_count = checked_count if checked_count
        OperationProgress.update!(progress_id, **attributes)
      end
    end

    def checked_count_text
      "#{ActiveSupport::NumberHelper.number_to_delimited(@checked_count)}件を確認" if @checked_count
    end

    def operation_target
      @resource.model
    end

    def message(text)
      Result.new(message: text, download_data: nil, download_filename: nil, download_content_type: nil, metadata: {})
    end
  end
end
