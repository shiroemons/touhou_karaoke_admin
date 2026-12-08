# frozen_string_literal: true

module Admin
  module ResourceRegistryBuilder
    FIELD_DEFAULTS = { type: :text, readonly: false, options: nil, placeholder: nil }.freeze
    OPERATION_SELECTIONS = %i[none list].freeze

    private

    # Field にない引数（旧一覧の index・sortable など）は Field.new が ArgumentError で止める。
    # 読み取り専用の項目はフォームに出ないので、入力の種類・選択肢・入力例は書かせない（書いても読まれない）
    def field(name, label:, **attributes)
      raise ArgumentError, "#{name} is readonly: type, options and placeholder are never read" if attributes[:readonly] && attributes.keys.intersect?(%i[type options placeholder])

      Field.new(name:, label:, **FIELD_DEFAULTS.merge(attributes))
    end

    def filter(name, label:, options:, type: :auto, lookup: nil, &block)
      Filter.new(name:, label:, type:, options:, apply: block, lookup:)
    end

    def operation(label, **attributes)
      validate_operation_selection!(label, attributes)
      validate_operation_execution!(label, attributes)
      operation_key = attributes.fetch(:key, attributes.fetch(:handler, attributes.fetch(:method_name, label))).to_s
      Operation.new(
        key: operation_key,
        action_key: attributes.fetch(:action_key, operation_key.camelize),
        label:,
        description: attributes.fetch(:description, operation_description(operation_key, attributes, label)),
        method_name: attributes.fetch(:method_name, nil),
        confirmation: attributes.fetch(:confirmation, nil),
        scope: attributes.fetch(:scope, :collection),
        handler: attributes.fetch(:handler, nil),
        inputs: attributes.fetch(:inputs, []),
        group: attributes.fetch(:group, '操作'),
        estimated_seconds: attributes.fetch(:estimated_seconds, nil),
        timeout_seconds: attributes.fetch(:timeout_seconds, default_timeout_seconds(attributes)),
        selection: attributes.fetch(:selection, :none),
        response: attributes.fetch(:response, :redirect),
        async: attributes.fetch(:async, false),
        repeat_while_created: attributes.fetch(:repeat_while_created, false),
        retry_strategy: attributes.fetch(:retry_strategy, default_retry_strategy(attributes)),
        max_attempts: attributes.fetch(:max_attempts, 1),
        metric: attributes.fetch(:metric, nil),
        targets: attributes.fetch(:targets, nil)
      )
    end

    def resource(**attributes)
      # Resource にないキーは止める（strong_parameters のように、ほかから作る値を書いても黙って無視されないように）
      unknown_keys = attributes.keys - Resource.members
      raise ArgumentError, "unknown resource attributes: #{unknown_keys.join(', ')}" if unknown_keys.any?

      Resource.new(
        key: attributes.fetch(:key),
        model: attributes.fetch(:model),
        label: attributes.fetch(:label),
        title: attributes.fetch(:title),
        includes: attributes.fetch(:includes, []),
        order: attributes.fetch(:order, nil),
        search: attributes.fetch(:search, []),
        filters: attributes.fetch(:filters, []),
        fields: attributes.fetch(:fields),
        operations: attributes.fetch(:operations, []),
        list: attributes.fetch(:list),
        edit_label: attributes.fetch(:edit_label, nil)
      )
    end

    def operation_description(operation_key, attributes, label)
      ResourceRegistry::OPERATION_DESCRIPTIONS.fetch(operation_key, attributes.fetch(:confirmation, "#{label}を実行します。"))
    end

    def default_timeout_seconds(attributes)
      attributes[:async] ? 30.minutes.to_i : nil
    end

    def default_retry_strategy(attributes)
      attributes[:repeat_while_created] ? :repeat_while_created : :none
    end

    def validate_operation_selection!(label, attributes)
      selection = attributes.fetch(:selection, :none)
      return if OPERATION_SELECTIONS.include?(selection)

      raise ArgumentError, "#{label} has an unknown selection: #{selection.inspect}"
    end

    def validate_operation_execution!(label, attributes)
      return unless attributes[:async]

      invalid_reasons = []
      invalid_reasons << 'file inputs cannot be serialized for background jobs' if file_input_operation?(attributes)
      invalid_reasons << 'download responses must be returned in the request' if attributes[:response] == :download
      # 一覧の条件（q・filters）はジョブへ渡さないので、一覧の条件で絞る操作はリクエストの中で動かす
      invalid_reasons << 'list-condition targets are resolved in the request' if attributes[:selection] == :list
      # 画面で選んだ ID も、ジョブへは渡さない
      invalid_reasons << 'checked targets are resolved in the request' if attributes[:targets]
      return if invalid_reasons.blank?

      raise ArgumentError, "#{label} cannot run asynchronously: #{invalid_reasons.join(', ')}"
    end

    def file_input_operation?(attributes)
      attributes.fetch(:inputs, []).any? { |input| input[:type] == :file }
    end
  end
end
