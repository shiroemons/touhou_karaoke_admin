# frozen_string_literal: true

module Admin
  # 編集フォームの入力と、変更履歴の項目名に使う（一覧の列は List の columns で決める）
  # readonly の項目はフォームに出さず、変更履歴の項目名にだけ使う
  # placeholder は入力の形の例（ラベルの代わりにはしない。項目名は label で必ず出す）
  Field = Data.define(:name, :label, :type, :readonly, :options, :placeholder)
end
