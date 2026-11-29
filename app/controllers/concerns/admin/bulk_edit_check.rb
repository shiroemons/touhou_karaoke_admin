# frozen_string_literal: true

module Admin
  # 一括編集 2 画面（原曲紐付け・配信URL編集）の「チェック → 反映」。
  # チェックは DB を変えずに結果を描き直す。反映は、チェックした入力のまま送られたときだけ DB を更新する
  # （チェックのあとで表や TSV を書き換えてから反映すると、確かめていない入力が DB に入っていた）。
  # 使う側は editor（チェックと反映をする編集の部品）と load_index（表の読み込み）を持つ
  module BulkEditCheck
    extend ActiveSupport::Concern

    included do
      helper_method :bulk_edit_pending?
    end

    # チェックし直した結果がエラーのときは、反映ボタンは押せないので「直してチェック」に案内する
    RECHECKED = {
      ok: 'チェックのあとで入力が変わったので、反映せずにチェックし直しました。結果を確かめてから、もう一度反映してください。',
      error: 'チェックのあとで入力が変わったので、反映せずにチェックし直しました。エラーを直して、もう一度チェックしてください。'
    }.freeze

    private

    # rechecked: 反映のときに入力がチェックのあとで変わっていたので、反映せずにチェックし直した（409 で返す）
    def render_check(rechecked: false)
      # TSV は描き直した欄に残す（反映で同じ TSV を送る。エラーのときは直して送り直せる）
      @bulk_tsv = bulk_tsv.presence
      @submitted_rows = @bulk_tsv ? {} : song_rows
      @preview_result = @bulk_tsv ? editor.preview_from_tsv(@bulk_tsv) : editor.preview_from_form_rows(@submitted_rows)
      # 反映できるチェックには、チェックした入力の印を持たせる（反映のときに、入力が変わっていないかを確かめる）
      @checked_input = checked_input_digest if @preview_result.errors.blank?
      load_index
      messages = [(RECHECKED.fetch(@preview_result.errors.present? ? :error : :ok) if rechecked), *@preview_result.errors].compact
      flash.now[:alert] = messages.join("\n") if messages.any?
      status = :conflict if rechecked
      status ||= @preview_result.errors.present? ? :unprocessable_content : :ok
      render :index, status:
    end

    # 印がないとき（チェックを通さない送信）は確かめない。画面の反映ボタンは、チェックのあとでないと押せない
    def changed_since_check?
      params[:checked_input].present? && params[:checked_input] != checked_input_digest
    end

    # 移る前に確かめる印。チェックがエラーのとき（送った表の値や TSV をそのまま描き直す）と、
    # 反映を待つチェック結果があるときに付ける（変更がないチェックには付けない）
    def bulk_edit_pending?
      @preview_result.present? && (@preview_result.errors.present? || @preview_result.rows.present?)
    end

    def preview_request?
      params[:mode] == 'preview'
    end

    def song_rows
      rows = params[:songs]
      return {} unless rows.respond_to?(:to_unsafe_h)

      rows.to_unsafe_h
    end

    def bulk_tsv
      params[:bulk_tsv].to_s.strip
    end

    # 反映に使う入力の印。TSV があるときは TSV で反映するので、TSV だけから作る
    def checked_input_digest
      Digest::SHA256.hexdigest(bulk_tsv.presence || song_rows.to_json)
    end
  end
end
