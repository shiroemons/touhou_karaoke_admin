# frozen_string_literal: true

module Admin
  # 画面の好み。cookie の名前・選べる値・既定値はここにだけ書き、JS には data 属性で渡す。
  # 書くのは画面のボタン（JS）で、サーバーは読むだけ。知らない値は既定値として扱う
  module DisplayPreferences
    extend ActiveSupport::Concern

    # cookie はポートで分かれない。開発中に同じ localhost で動く、ほかのアプリの cookie と名前が重ならないようにする
    COOKIE_PREFIX = 'touhou_karaoke_admin_'
    # 名前 => 選べる値（先頭が既定）
    CHOICES = {
      # ページの幅: 読みやすい幅で中央に置く／画面いっぱい
      page_width: %w[center full],
      # 一覧の続きの出し方: ページを送る／下まで読むと続きを読み込む
      list_paging: %w[pages continuous],
      # テーマ: OS に合わせる／ライト／ダーク
      color_scheme: %w[system light dark]
    }.freeze

    included do
      helper_method :admin_preference, :admin_preference_cookie
    end

    private

    def admin_preference(name)
      choices = CHOICES.fetch(name)
      stored = cookies[admin_preference_cookie(name)]
      choices.include?(stored) ? stored : choices.first
    end

    def admin_preference_cookie(name)
      "#{COOKIE_PREFIX}#{name}"
    end
  end
end
