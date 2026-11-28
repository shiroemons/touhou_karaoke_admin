module Admin
  module OperationsHelper
    def admin_operation_summary(operation)
      truncate(strip_tags(operation.description.to_s.squish), length: 92)
    end

    def admin_operation_status_labels(operation)
      labels = []
      labels << '選択必須' if operation.selection == :required
      labels << '入力あり' if operation.inputs.present?
      labels << 'バックグラウンド' if operation.async
      labels.presence || ['すぐ実行']
    end

    def admin_operation_cta(operation)
      return '対象を選択して実行' if operation.selection == :required
      return '入力して実行' if operation.inputs.present?

      '実行内容を確認'
    end

    def admin_operation_target_scope(operation, record: nil)
      return :record if record.present?
      return :selected if operation.selection == :required
      return :all if operation.selection == :none

      :selected_or_all
    end

    def admin_operation_target_label(operation, record: nil)
      case admin_operation_target_scope(operation, record:)
      when :record
        'このレコード'
      when :selected
        '選択した対象'
      when :all
        '全件（検索・絞り込み条件は対象外）'
      else
        '選択した対象、または全件'
      end
    end

    def admin_resource_operation_visible?(resource, operation, operation_scope)
      return true unless operation_scope == :collection
      return true if operation.selection != :none

      !WorkflowDefinition.operation_pair?(resource.key, operation.key)
    end
  end
end
