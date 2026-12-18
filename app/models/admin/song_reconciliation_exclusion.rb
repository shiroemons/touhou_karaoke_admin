# frozen_string_literal: true

module Admin
  class SongReconciliationExclusion < ApplicationRecord
    self.table_name = 'admin_song_reconciliation_exclusions'

    belongs_to :dam, class_name: 'Song'
    belongs_to :joy, class_name: 'Song'

    def self.visible_to(songs)
      where(dam_id: songs.select(:id), joy_id: songs.select(:id))
    end
  end
end
