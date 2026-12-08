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

    test 'covers one page without through' do
      window = PageWindow.new(requested: '2', total_count: 101, per_page: 50)

      assert_equal [2, 2], [window.page, window.last_page]
      assert_equal [51, 100], [window.first_position, window.last_position]
      assert_not window.full?
    end

    test 'covers the pages up to through, and the tail is only the last of them' do
      window = PageWindow.new(requested: '1', through: '3', total_count: 101, per_page: 50)
      range = window.paginate(Song.all)
      tail = window.tail.paginate(Song.all)

      assert_equal [1, 3], [window.page, window.last_page]
      assert_equal [1, 101], [window.first_position, window.last_position]
      assert_equal [0, 150], [range.offset_value, range.limit_value]
      assert_equal [100, 50], [tail.offset_value, tail.limit_value]
    end

    test 'clamps through between the page and the last page' do
      last_page = ->(through) { PageWindow.new(requested: '2', through:, total_count: 201, per_page: 50).last_page }

      assert_equal 5, last_page.call((10**20).to_s)
      ['1', '0', '-1', 'abc', nil, %w[3]].each { |through| assert_equal 2, last_page.call(through), through.inspect }
    end

    test 'never covers more than the limit, however large through is' do
      window = PageWindow.new(requested: '3', through: '9999', total_count: 5_000, per_page: 50)

      assert window.full?
      assert_equal 3 + PageWindow::MAX_PAGES - 1, window.last_page
    end
  end
end
