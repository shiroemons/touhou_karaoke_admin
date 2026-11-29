# frozen_string_literal: true

module Admin
  # 一覧の検索語を、語ごとの ILIKE パターンに直す。表記ゆれは入力側だけで吸収し、DB の値には手を入れない
  #
  # - NFKC で全角英数字・半角カナ・全角空白をそろえる
  # - 空白で区切って最大 3 語（語どうしは AND で絞る）
  # - 語ごとに、ひらがな・カタカナ・全角英数記号の形も作る（DB 側の表記に合わせて、どれかが当たればよい）
  # - 波線（~ 〜 ～ ∼）は 1 文字のワイルドカードにする（DB 側の波線の文字がまちまちなので）
  module SearchTerms
    MAX_TERMS = 3
    WAVE_DASHES = /[~〜～∼]/
    HIRAGANA = 'ぁ-ゖ'
    KATAKANA = 'ァ-ヶ'
    ASCII = '!-~'
    FULLWIDTH = '！-～'

    module_function

    # [[語 1 のパターン...], [語 2 のパターン...]]。検索語がなければ空
    def patterns(query)
      query.to_s.unicode_normalize(:nfkc).split(/[[:space:]]+/).compact_blank.first(MAX_TERMS).map { |term| term_patterns(term) }
    end

    def term_patterns(term)
      variants = [term, term.tr(KATAKANA, HIRAGANA), term.tr(HIRAGANA, KATAKANA), term.tr(ASCII, FULLWIDTH)]
      variants.map { |variant| "%#{ActiveRecord::Base.sanitize_sql_like(variant).gsub(WAVE_DASHES, '_')}%" }.uniq
    end
  end
end
