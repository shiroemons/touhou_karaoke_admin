# frozen_string_literal: true

module Admin
  Resource = Data.define(
    :key,
    :model,
    :label,
    :title,
    :includes,
    :order,
    :search,
    :filters,
    :fields,
    :operations,
    :list
  ) do
    def controller_name
      key.to_s.pluralize
    end

    def route_name
      key.to_s.pluralize
    end

    def param_key
      key
    end

    def form_fields
      fields.reject(&:readonly)
    end

    # 受け取る値は編集できる項目から作る（入力欄と受け取る値がずれると、保存したと出て値が黙って捨てられる）
    def strong_parameters
      form_fields.map(&:name)
    end

    def filter_by_name(name)
      filters.find { |filter| filter.name.to_s == name.to_s }
    end
  end
end
