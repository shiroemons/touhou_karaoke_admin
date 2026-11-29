module Admin
  module ResourcePathHelper
    def admin_resources_path(resource, options = {})
      public_send("admin_#{resource.route_name}_path", options)
    end

    def admin_resource_path(resource, record, options = {})
      public_send("admin_#{resource.key}_path", record, options)
    end

    def new_admin_resource_path(resource)
      public_send("new_admin_#{resource.key}_path")
    end

    def edit_admin_resource_path(resource, record)
      public_send("edit_admin_#{resource.key}_path", record)
    end

    def admin_resource_operation_path(resource, record, operation_identifier, options = {})
      public_send("operation_admin_#{resource.key}_path", record, options.merge(operation: operation_identifier))
    end

    def admin_resource_collection_operation_path(resource, operation_identifier, options = {})
      public_send("operation_admin_#{resource.route_name}_path", options.merge(operation: operation_identifier))
    end

    # options はほかのクエリ（実行した直後の operation_progress_id など）
    def admin_operation_path(resource, record, operation_identifier, options = {})
      if record.present?
        admin_resource_operation_path(resource, record, operation_identifier, options)
      else
        admin_resource_collection_operation_path(resource, operation_identifier, options)
      end
    end

    def admin_resource_operation_progress_path(resource, record, operation_identifier, progress_id)
      public_send("operation_progress_admin_#{resource.key}_path", record, operation: operation_identifier, operation_progress_id: progress_id)
    end

    def admin_resource_collection_operation_progress_path(resource, operation_identifier, progress_id)
      public_send("operation_progress_admin_#{resource.route_name}_path", operation: operation_identifier, operation_progress_id: progress_id)
    end

    def admin_operation_progress_path(resource, record, operation_identifier, progress_id)
      if record.present?
        admin_resource_operation_progress_path(resource, record, operation_identifier, progress_id)
      else
        admin_resource_collection_operation_progress_path(resource, operation_identifier, progress_id)
      end
    end
  end
end
