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
    :strong_parameters,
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

    def filter_by_name(name)
      filters.find { |filter| filter.name.to_s == name.to_s }
    end
  end
end
