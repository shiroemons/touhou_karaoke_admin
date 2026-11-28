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
    :max_attempts
  )
end
