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
    :metric
  )
end
