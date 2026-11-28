# frozen_string_literal: true

module Admin
  # sort_by: 表示用の項目（helper で作る値など）を、実際の列で並べ替えるときに指定する
  Field = Data.define(:name, :label, :type, :index, :show, :form, :readonly, :sortable, :sort_by, :options, :link, :helper, :count_association)
  # type: :reference は選択肢を持たず、ID やコードで絞る（値は形だけ確かめ、ラベルは lookup で引く）
  Filter = Data.define(:name, :label, :type, :options, :apply, :lookup)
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

  # 一覧の定義（どのリソースも持つ）。列はここで決め、fields の index・sortable・sort_by・count_association は見ない
  # （旧一覧が使っていた項目。定義から外すのは別の機会にする）
  #
  # - columns: 表の列。priority は :primary（常時・2 列まで）／:secondary（md 以上）／:wide（xl 以上）。
  #   cell は admin/records/cells/_<cell> のパーシャル名（なければ format で書く: :text・:date・:number）。
  #   width は md 以上の列幅の種類（:main・:code・:date・:icons。なしは残りを等分）。結果ごとに列がずれないよう表は固定幅で組む
  # - segment: 排他の選択（全種別｜DAM｜JOY｜うたスキ など）。filter・グループの名前（label）・「すべて」の名前（all_label）・
  #   選択肢の短い名前（labels: { 値 => 名前 }）
  # - chips: 要対応や頻出の条件を 1 押しで切り替えるチップ。metric を指定すると、絞り込みも件数も Admin::Metrics から引く
  #   （押した先の件数とチップの数字がずれないように）
  # - more: 「＋条件」に入れるフィルター名と、出す選択肢
  # - select: 表示用に相関サブクエリで読む列（{ 別名 => SQL }）。先読みのクエリを増やさないため
  # - header_links: 一覧の見出しの横に出すリンク（{ label:, path:, pc_only: }）
  # - empty_links: 0 件のとき、同じ検索語で探しに行ける一覧のリソースキー
  # - searchable: 検索窓を出すか（全件を出す短い一覧は false）
  # - tabs: 一覧の上に出す、同じ仲間の一覧への切り替え（リソースキーの並び。状態は持たないただのリンク）
  # - summary: 一覧の上に出す要約（admin/records/summaries/_<名前> のパーシャル）。一覧の条件に関係なく全体を出す
  List = Data.define(:columns, :segment, :chips, :more, :select, :includes, :header_links, :empty_links, :per_page, :search_placeholder,
                     :searchable, :tabs, :summary)
  Column = Data.define(:key, :label, :priority, :sort, :cell, :format, :align, :width)
  Chip = Data.define(:filter, :value, :label, :metric)
  Segment = Data.define(:filter, :label, :all_label, :labels)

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
    :associations,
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
      fields.select { |field| field.form && !field.readonly }
    end

    def filter_by_name(name)
      filters.find { |filter| filter.name.to_s == name.to_s }
    end
  end

  class ResourceRegistry
    FULL_JOYSOUND_MUSIC_POST_MAINTENANCE_DESCRIPTION = OperationDescriptions::FULL_JOYSOUND_MUSIC_POST_MAINTENANCE
    FETCH_JOYSOUND_TOUHOU_SONGS_DESCRIPTION = OperationDescriptions::FETCH_JOYSOUND_TOUHOU_SONGS
    OPERATION_DESCRIPTIONS = OperationDescriptions::ALL

    class << self
      include ResourceRegistryDefinitions

      def all
        @all ||= build_resources.index_by(&:key)
      end

      def fetch(key)
        all.fetch(key.to_sym)
      end
    end
  end
end
