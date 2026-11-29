module Admin
  module TimestampsHelper
    def admin_change_log_event_label(change_log)
      { 'create' => '追加', 'update' => '更新', 'destroy' => '削除' }.fetch(change_log.event, change_log.event)
    end

    def admin_change_log_value(value)
      value.presence || '未設定'
    end
  end
end
