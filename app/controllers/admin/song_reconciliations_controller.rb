# frozen_string_literal: true

module Admin
  class SongReconciliationsController < BaseController
    include SongReconciliationListing

    before_action :set_filters
    rescue_from SongReconciliation::Conflict, ActiveRecord::StaleObjectError, ActiveRecord::RecordNotUnique, ActiveRecord::Deadlocked, with: :conflict
    rescue_from SongReconciliation::InvalidSelection, with: :invalid_selection

    def index
      load_listing
    end

    def new
      load_pair
      @comparison = sign(:compare)
      unless @pair.copy?
        @extra_originals = OriginalSong.non_duplicated.where.not(title: Song::ORIGINAL_OR_OTHER_TITLES)
                                       .where.not(code: @pair.codes).preload(:original).order(:title, :code)
      end

      render :new, layout: 'admin_reconciliation_dialog' if @dialog
    end

    def preview
      load_pair
      check_state!(verified(:compare))
      choose(mode: scalar_param(:mode), codes: params.fetch(:codes, []), columns: params.fetch(:columns, []))
      @confirmation = sign(:apply)
      return unless @dialog

      # 選び直すときに入力を復元できるよう、編集フォームは残して差分だけを差し替える。
      html = render_to_string(:preview, formats: [:html], layout: false)
      render turbo_stream: turbo_stream.update('reconciliation-preview', html:)
    end

    def create
      token = verified(:apply)
      Song.transaction do
        load_pair(lock: true, extra_codes: token.fetch('selection').fetch('codes'))
        raise SongReconciliation::Conflict unless token['before'] == @plan.fingerprint

        choose(**token.fetch('selection').symbolize_keys)
        check_state!(token)
        raise SongReconciliation::InvalidSelection unless params[:confirm] == '1'
        raise SongReconciliation::InvalidSelection if @pair.reference? && params[:same_song] != '1'
        raise SongReconciliation::InvalidSelection if @plan.removes? && params[:remove] != '1'

        @plan.save!(actor_name: current_user.name)
      end
      names = @plan.changes.map { |change| change.entry.song.karaoke_type }.join('・')
      field = @pair.urls_only? ? 'URL' : '原曲'
      notice = "「#{@plan.changes.first.entry.song.title}」の#{field}を更新しました（#{names}、#{@plan.changes.size}曲）。"
      return refresh_listing(notice) if @dialog

      redirect_to @return_path, status: :see_other, notice:
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotSaved => e
      Rails.logger.error("原曲照合の保存失敗 #{@pair.ids} #{e.message}")
      flash.now[:alert] = I18n.t('admin.song_reconciliation.failed')
      render_retry(:unprocessable_content)
    end

    private

    def set_filters
      @dialog = turbo_frame_request_id == Admin::RecordsHelper::EDIT_DIALOG_FRAME
      @origin = policy_scope(Song).find(scalar_param(:song_id)) if scalar_param(:song_id).present?
      @filters = { q: scalar_param(:q).to_s.strip.presence, song_id: @origin&.id, page: scalar_param(:page),
                   confidence: scalar_param(:confidence).presence_in(SongTitleMatcher::LEVELS.keys),
                   kind: scalar_param(:kind).presence_in(%w[missing different urls]) }.compact
      @return_path = @origin ? admin_song_path(@origin) : admin_song_reconciliations_path(@filters)
    end

    def refresh_listing(notice)
      # 一覧をPOSTで復元した直後でも同じ条件を使い、更新前の一括選択用トークンも入れ替える。
      load_listing
      html = render_to_string(:index, formats: [:html], layout: false)
      render turbo_stream: [
        turbo_stream.replace('reconciliation-list', html:),
        turbo_stream.append(Admin::UiHelper::TOAST_REGION, partial: 'admin/ui/toast', locals: { message: notice })
      ]
    end

    def load_pair(lock: false, extra_codes: [])
      @pair = query.find(scalar_param(:dam_id), scalar_param(:joy_id), lock:)
      raise SongReconciliation::Conflict unless @pair

      @pair.entries.each { |entry| authorize entry.song, :show? }
      # 一括保存と同じ順で、手動追加分もまとめてロックする。
      catalog = SongReconciliation.catalog(@pair.codes | extra_codes, lock: true) if lock
      @plan = SongReconciliation.new(@pair, catalog:)
      @pair_params = @filters.merge(@pair.ids)
    end

    def choose(**selection)
      @before = @plan.fingerprint
      @plan.select!(**selection)
      @plan.changes.each { |change| authorize change.entry.song, :update? }
    end

    def sign(step)
      payload = { 'state' => @plan.fingerprint, 'before' => @before, 'selection' => @plan.selection&.stringify_keys }
      verifier.generate(payload, purpose: purpose(step), expires_in: 15.minutes)
    end

    def check_state!(token)
      raise SongReconciliation::Conflict unless token['state'] == @plan.fingerprint
    end

    def conflict
      flash.now[:alert] = I18n.t('admin.song_reconciliation.conflict')
      render_retry(:conflict)
    end

    def invalid_selection
      flash.now[:alert] = I18n.t('admin.song_reconciliation.invalid_selection')
      render_retry(:unprocessable_content)
    end

    def render_retry(status)
      render :retry, status:, layout: @dialog ? 'admin_reconciliation_dialog' : 'admin_next'
    end
  end
end
