module Admin
  module ResourcesHelper
    def admin_record_title(resource, record)
      return record.to_s unless resource

      title = resource.title.respond_to?(:call) ? resource.title.call(record) : record.public_send(resource.title)
      title.presence || record.to_s
    end

    def admin_record_destroy_confirmation(resource, record)
      title = admin_record_title(resource, record)

      "#{resource.label}「#{title}」を削除します。この操作は取り消せません。削除してよろしいですか？"
    end
  end
end
