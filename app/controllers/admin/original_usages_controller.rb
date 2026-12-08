# frozen_string_literal: true

module Admin
  # 使用曲数のグラフ（原曲・原作の一覧とタブの組）
  class OriginalUsagesController < BaseController
    # 画面で切り替えられるもの。どちらも先頭が初めの表示
    CHOICES = { by: %i[works songs], order: %i[ranked original] }.freeze

    def show
      @selected = CHOICES.to_h { |name, values| [name, values.find { |value| value.to_s == scalar_param(name) } || values.first] }
      @usage = OriginalUsage.new(order: @selected[:order])
    end
  end
end
