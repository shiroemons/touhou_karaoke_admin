# frozen_string_literal: true

module Admin
  # 種別（3 種）と状態（5 種）の表示の対応表。色は CSS の tone クラスで決め、ここでは名前だけ持つ
  module Badges
    Kind = Data.define(:label, :tone)
    Status = Data.define(:label, :icon, :tone)

    KINDS = {
      'DAM' => Kind.new(label: 'DAM', tone: 'dam'),
      'JOYSOUND' => Kind.new(label: 'JOYSOUND', tone: 'joy'),
      'JOYSOUND(うたスキ)' => Kind.new(label: 'うたスキ', tone: 'utasuki')
    }.freeze

    # 「古い（14 日以上前）」は状態を増やさず、完了の横に注意の文字を添える
    STATUSES = {
      'pending' => Status.new(label: '未実行', icon: 'circle', tone: 'pending'),
      'running' => Status.new(label: '実行中', icon: 'loader-circle', tone: 'running'),
      'completed' => Status.new(label: '完了', icon: 'circle-check', tone: 'completed'),
      'partial' => Status.new(label: '一部失敗', icon: 'triangle-alert', tone: 'partial'),
      'failed' => Status.new(label: '失敗', icon: 'circle-x', tone: 'failed')
    }.freeze

    module_function

    def kind(karaoke_type)
      KINDS.fetch(karaoke_type) { Kind.new(label: karaoke_type.to_s, tone: 'neutral') }
    end

    def status(state)
      STATUSES.fetch(state.to_s == 'queued' ? 'running' : state.to_s) { STATUSES.fetch('pending') }
    end
  end
end
