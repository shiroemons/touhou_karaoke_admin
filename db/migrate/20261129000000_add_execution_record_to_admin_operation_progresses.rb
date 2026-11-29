class AddExecutionRecordToAdminOperationProgresses < ActiveRecord::Migration[8.1]
  # 進捗の行を、終わったあとも「前回いつ・どうなったか」を引ける実行記録として残すための列
  def change
    change_table :admin_operation_progresses, bulk: true do |t|
      t.string :operation_key
      t.datetime :finished_at
      t.jsonb :result, null: false, default: {}
    end

    add_index :admin_operation_progresses, %i[operation_key created_at], name: "index_admin_operation_progresses_on_key_and_created_at"
  end
end
