# frozen_string_literal: true

module Admin
  class SongReconciliationBatchesController < BaseController
    include SongReconciliationListing

    InvalidSelection = SongReconciliation::InvalidSelection
    rescue_from SongReconciliation::Conflict, ActiveRecord::StaleObjectError, ActiveRecord::RecordNotUnique, ActiveRecord::Deadlocked, with: :conflict
    rescue_from InvalidSelection, with: :invalid_selection

    def preview
      revision = scalar_param(:revision) == '1'
      recovery = scalar_param(:recover) == '1'
      step = revision ? :batch_apply : :batch_list
      read_token(recovery ? :batch_recovery : step)
      keys = strings(params[:selected], limit: SongReconciliationBatch::LIMIT)
      raise InvalidSelection unless (keys - @rows.keys).empty?

      @rows = @rows.slice(*keys)
      @batch = SongReconciliationBatch.new(query, @rows, kind: @kind)
      @columns = strings(params[:columns], limit: Song::SERVICE_URL_COLUMNS.size) unless revision || recovery
      raise InvalidSelection unless (@columns - Song::SERVICE_URL_COLUMNS.map(&:to_s)).empty?
      raise InvalidSelection if @kind != 'missing' && @columns.any?
      raise InvalidSelection if recovery && params.key?(:rows)

      prepare(inputs: row_inputs(keys, revision:))
      render_preview
    end

    def reselect
      read_token(:batch_apply)
      @origin = policy_scope(Song).find(@filters[:song_id]) if @filters[:song_id]
      load_listing(previous: @rows.values.index_by { |row| row.fetch('ids') })
      render 'admin/song_reconciliations/index'
    end

    def create
      read_token(:batch_apply)
      raise InvalidSelection unless scalar_param(:confirm) == '1'

      @batch = SongReconciliationBatch.new(query, @rows, kind: @kind)
      Song.transaction do
        prepare(lock: true)
        @batch.save!(actor_name: current_user.name, same_song: strings(params[:same_song]), remove: strings(params[:remove]))
      end
      redirect_to admin_song_reconciliations_path(@filters), status: :see_other, notice: "一括反映しました。#{@batch.summary}"
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotSaved => e
      Rails.logger.error("原曲の一括反映に失敗 #{e.message}")
      flash.now[:alert] = I18n.t('admin.song_reconciliation.failed')
      render :retry, status: :unprocessable_content
    end

    private

    def read_token(step)
      authorize Song, :index?
      data = verified(step)
      @filters = data.fetch('filters').symbolize_keys
      @kind = @filters.fetch(:kind)
      @columns = data.fetch('columns')
      @rows = data.fetch('rows')
    end

    def strings(values, limit: SongReconciliationBatch::LIMIT)
      return [] if values.nil?

      raise InvalidSelection unless values.is_a?(Array) && values.size <= limit && values.uniq.size == values.size
      raise InvalidSelection unless values.all? { |value| value.is_a?(String) && value.present? && value.bytesize <= 255 }

      values
    end

    def row_inputs(keys, revision:)
      fields = params.fetch(:rows, {})
      raise InvalidSelection unless fields.is_a?(ActionController::Parameters) && (fields.keys - keys).empty?

      fields.keys.index_with do |key|
        row = fields[key]
        raise InvalidSelection unless row.is_a?(ActionController::Parameters) && (row.keys - %w[mode codes columns]).empty?
        # 一覧に戻ったときの個別調整も、署名された組とコピー可能な原曲・URLだけに制限する。
        raise InvalidSelection if !revision && @kind == 'missing' && row[:mode] != 'copy'

        { 'mode' => row[:mode], 'codes' => strings(row[:codes], limit: 1000), 'columns' => strings(row[:columns], limit: Song::SERVICE_URL_COLUMNS.size) }
      end
    end

    def prepare(inputs: {}, lock: false)
      @batch.prepare!(inputs:, columns: @columns, lock:) do |pair|
        pair.entries.each { |entry| authorize entry.song, :show? }
      end
      @batch.plans.each_value do |plan|
        plan.changes.each { |change| authorize change.entry.song, :update? }
      end
    end

    def render_preview
      @confirmation = batch_token(:batch_apply, @batch.confirmed_rows)
      load_extra_originals if @kind == 'different'
      @inline = request.headers['X-Reconciliation-Preview'] == '1'
      return render :preview, layout: false if @inline

      render :preview
    end

    def conflict
      @failed = @batch&.conflicts || {}
      if @failed.any? && @batch.plans.any?
        @remaining = @batch.plans.keys
        @recovery = batch_token(:batch_recovery, @batch.confirmed_rows)
      end
      flash.now[:alert] = if @failed.any?
                            I18n.t('admin.song_reconciliation.batch_conflict', count: @failed.size)
                          elsif @batch
                            I18n.t('admin.song_reconciliation.batch_busy')
                          else
                            I18n.t('admin.song_reconciliation.batch_expired')
                          end
      render :retry, status: :conflict
    end

    def invalid_selection
      flash.now[:alert] = I18n.t('admin.song_reconciliation.batch_invalid')
      render :retry, status: :unprocessable_content
    end
  end
end
