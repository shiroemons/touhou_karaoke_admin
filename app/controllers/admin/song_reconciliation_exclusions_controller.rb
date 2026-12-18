# frozen_string_literal: true

module Admin
  class SongReconciliationExclusionsController < BaseController
    include SongReconciliationListing

    def index
      authorize Song, :index?
      scope = SongReconciliationExclusion.visible_to(policy_scope(Song)).order(created_at: :desc, id: :desc)
      @window = PageWindow.new(requested: scalar_param(:page), total_count: scope.count, per_page: SongReconciliationBatch::LIMIT)
      @exclusions = @window.paginate(scope).preload(dam: :display_artist, joy: :display_artist)
    end

    def create
      data = verified(:exclude)
      Song.transaction do
        pair = query.find(*data.fetch('ids'), lock: true)
        raise SongReconciliation::Conflict unless pair

        authorize_pair(pair.entries.map(&:song))
        raise SongReconciliation::Conflict unless SongReconciliation.new(pair).fingerprint == data.fetch('before')

        SongReconciliationExclusion.create!(dam: pair.dam.song, joy: pair.joy.song, actor_name: current_user.name)
      end
      redirect_to admin_song_reconciliations_path(data.fetch('filters')), status: :see_other, notice: I18n.t('admin.song_reconciliation.excluded')
    rescue SongReconciliation::Conflict, ActiveRecord::RecordNotUnique
      redirect_to admin_song_reconciliations_path, status: :see_other, alert: I18n.t('admin.song_reconciliation.exclusion_conflict')
    end

    def destroy
      exclusion = SongReconciliationExclusion.visible_to(policy_scope(Song)).preload(:dam, :joy).find(params.expect(:id))
      authorize_pair([exclusion.dam, exclusion.joy])
      exclusion.destroy!
      redirect_to admin_song_reconciliation_exclusions_path(page: scalar_param(:page)), status: :see_other, notice: I18n.t('admin.song_reconciliation.restored')
    end

    private

    def authorize_pair(songs)
      songs.each do |song|
        authorize song, :show?
        authorize song, :update?
      end
    end
  end
end
