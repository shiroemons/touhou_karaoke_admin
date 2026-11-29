module Admin
  module FieldInputsHelper
    def admin_field_input(form, field, input_options = {})
      input_options = input_options.merge(placeholder: field.placeholder) if field.placeholder.present?

      case field.type
      when :select
        form.select(field.name, Array(field.options).map { |option| [option, option] }, { include_blank: true }, input_options)
      when :belongs_to_select
        form.select(field.name, field_options(field), { include_blank: true }, input_options)
      when :number
        form.number_field(field.name, input_options)
      when :boolean
        form.check_box(field.name, input_options)
      when :date
        form.date_field(field.name, input_options)
      else
        form.text_field(field.name, input_options)
      end
    end

    def field_options(field) = field.options.respond_to?(:call) ? field.options.call : Array(field.options)
  end
end
