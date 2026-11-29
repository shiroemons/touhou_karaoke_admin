# frozen_string_literal: true

require 'test_helper'

module Admin
  class PageWindowTest < ActiveSupport::TestCase
    test 'clamps the requested page between the first and the last page' do
      window = ->(requested) { PageWindow.new(requested:, total_count: 101, per_page: 50) }

      assert_equal 3, window.call('2').total_pages
      assert_equal 2, window.call('2').page
      assert_equal 50, window.call('2').offset
      # 反映で行が減ったあとの戻り先と、OFFSET があふれる大きさは最後のページへ
      assert_equal 3, window.call('4').page
      assert_equal 3, window.call((10**20).to_s).page
      # 0・負の数・数でない値・配列は最初のページへ
      %w[0 -1 abc].each { |requested| assert_equal 1, window.call(requested).page }
      assert_equal 1, window.call(%w[2]).page
      assert_equal 1, window.call(nil).page
    end

    test 'has one page even when nothing matches' do
      window = PageWindow.new(requested: '5', total_count: 0, per_page: 50)

      assert_equal 1, window.total_pages
      assert_equal 1, window.page
      assert_equal 0, window.offset
    end
  end
end
