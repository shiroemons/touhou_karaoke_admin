# frozen_string_literal: true

module Admin
  # 一括編集 2 画面（原曲紐付け・配信URL編集）の「チェック → 反映」。
  # チェックは DB を変えずに結果を描き直す。反映は、チェックした入力のまま送られたときだけ DB を更新する
  # （チェックのあとで表や TSV を書き換えてから反映すると、確かめていない入力が DB に入っていた）。
  # 使う側は editor・song_rows・bulk_tsv・load_index を持つ
  module BulkEditCheck
    extend ActiveSupport::Concern

    CHANGED_SINCE_CHECK = 'チェックのあとで入力が変わったので、反映せずにチェックし直しました。結果を確かめてから、もう一度反映してください。'

    private

    def render_check(alert: nil, status: nil)
      # TSV は描き直した欄に残す（反映で同じ TSV を送る。エラーのときは直して送り直せる）
      @bulk_tsv = bulk_tsv.presence
      @submitted_rows = @bulk_tsv ? {} : song_rows
      @preview_result = @bulk_tsv ? editor.preview_from_tsv(@bulk_tsv) : editor.preview_from_form_rows(@submitted_rows)
      # 反映できるチェックには、チェックした入力の印を持たせる（反映のときに、入力が変わっていないかを確かめる）
      @checked_input = checked_input_digest if @preview_result.errors.blank?
      load_index
      messages = [alert, *@preview_result.errors].compact
      flash.now[:alert] = messages.join("\n") if messages.any?
      render :index, status: status || (@preview_result.errors.present? ? :unprocessable_content : :ok)
    end

    # 印がないとき（チェックを通さない送信）は確かめない。画面の反映ボタンは、チェックのあとでないと押せない
    def changed_since_check?
      params[:checked_input].present? && params[:checked_input] != checked_input_digest
    end

    # 反映に使う入力の印。TSV があるときは TSV で反映するので、TSV だけから作る
    def checked_input_digest
      Digest::SHA256.hexdigest(bulk_tsv.presence || song_rows.to_json)
    end
  end
end
