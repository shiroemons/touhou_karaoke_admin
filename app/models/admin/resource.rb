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
    :list,
    # 詳細の編集ボタンと、編集の見出しの文言（「外部リンクを編集」）。どちらもここから出す
    # （ボタンと見出しを別々に書くと、「外部リンクを編集」を押して「〈曲名〉を編集」が開くように、押したものと開いたものが食い違う）。
    # 組み立てずに文言のまま持つ（「URL を編集」のように、英字の後ろの空きを呼び名ごとに決めるため）
    :edit_label
  ) do
    # 詳細の編集ボタンの文言。edit_label がなければ「編集」（そのときの見出しは「〈記録の名前〉を編集」）
    def edit_button_label
      edit_label || '編集'
    end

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
