# frozen_string_literal: true

module Admin
  Operation = Data.define(
    :key,
    :action_key,
    :label,
    :description,
    :method_name,
    :confirmation,
    :scope,
    :handler,
    :inputs,
    :group,
    :estimated_seconds,
    :timeout_seconds,
    :selection,
    :response,
    :async,
    :repeat_while_created,
    :retry_strategy,
    :max_attempts,
    # 対象の件数を出す指標（Metrics のキー）。一覧の条件で絞らない操作でも、何件が対象かをページに出す
    :metric,
    # 対象の並びを返す処理。あれば操作ページに対象を全部並べ、チェックの残った ID（target_ids）だけを実行に渡す
    :targets
  )
end
