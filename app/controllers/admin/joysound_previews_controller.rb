# frozen_string_literal: true

module Admin
  # JOYSOUND のリンクのプレビュー（Admin::LinkPreview の card）。リンクにマウスを乗せたとき、turbo-frame が読む。
  # 読めなかったときも同じ枠で返す（枠のない応答だと、Turbo がページ全体をその応答に移してしまう）
  class JoysoundPreviewsController < BaseController
    CACHE_PERIOD = 10.minutes

    layout false

    def show
      @preview = JoysoundPagePreview.fetch(params[:kind], params[:id])
      # 同じリンクに何度も乗せたときに読み直さない。読めなかった結果は残さず、次に乗せたときに読み直す
      @preview.found? ? expires_in(CACHE_PERIOD) : no_store
    end
  end
end
