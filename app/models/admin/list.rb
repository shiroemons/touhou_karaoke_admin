# frozen_string_literal: true

module Admin
  # 一覧の定義（どのリソースも持つ）。表の列・並べ替え・件数の列はここで決める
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
end
