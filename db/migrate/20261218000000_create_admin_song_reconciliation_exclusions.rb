class CreateAdminSongReconciliationExclusions < ActiveRecord::Migration[8.1]
  def change
    create_table :admin_song_reconciliation_exclusions, id: :uuid do |t|
      t.references :dam, type: :uuid, null: false, index: false, foreign_key: { to_table: :songs, on_delete: :cascade }
      t.references :joy, type: :uuid, null: false, foreign_key: { to_table: :songs, on_delete: :cascade }
      t.string :actor_name, null: false
      t.timestamps
      t.index %i[dam_id joy_id], unique: true
    end
  end
end
