# frozen_string_literal: true

module Admin
  module Resources
    # 配信機種の新しい一覧の定義。リソースの定義が長くなりすぎないよう分けておく
    module KaraokeDeliveryModelList
      private

      def karaoke_delivery_model_list
        list(
          # 配信機種は数十件なので全件を 1 ページに出し、検索窓もページ送りも置かない（ヘッダーの検索窓は残る）
          searchable: false,
          per_page: 200,
          columns: [
            column(:name, label: '機種名', priority: :primary, sort: :name, cell: :delivery_model_name, width: :main),
            column(:karaoke_type, label: '種別', priority: :primary, cell: :delivery_model_kind, width: :code),
            column(:order, label: '表示順', sort: :order, cell: :delivery_model_order, align: :end, width: :code)
          ],
          # 選択肢の名前は種別のバッジと配信曲のセグメントにそろえる（JOYSOUND は「JOY」）
          segment: segment(:karaoke_type, label: '種別', all_label: '全種別', labels: { JOYSOUND: 'JOY' })
        )
      end
    end
  end
end
