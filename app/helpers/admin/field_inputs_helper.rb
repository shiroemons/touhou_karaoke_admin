module Admin
  module FieldInputsHelper
    # URL の入力欄。スマホで URL 用のキーボードを出し、先頭の大文字化（Https://）・自動修正・スペルチェックを止める。
    # type は text のままにする（type="url" にすると、ブラウザが完全な URL かを確かめて送信を止め、エラーの出方がほかの項目と
    # 変わる。形の確かめと整えはサーバーに任せる）
    URL_INPUT_OPTIONS = { inputmode: 'url', autocapitalize: 'none', autocorrect: 'off', spellcheck: 'false' }.freeze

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
      when :url
        form.text_field(field.name, URL_INPUT_OPTIONS.merge(input_options))
      else
        form.text_field(field.name, input_options)
      end
    end

    def field_options(field) = field.options.respond_to?(:call) ? field.options.call : Array(field.options)
  end
end
