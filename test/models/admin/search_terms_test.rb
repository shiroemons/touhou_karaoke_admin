# frozen_string_literal: true

require 'test_helper'

module Admin
  class SearchTermsTest < ActiveSupport::TestCase
    test 'splits on any space and keeps at most three terms' do
      assert_equal %w[%a% %b% %c%], SearchTerms.patterns("a　b  c d").map(&:first)
      assert_empty SearchTerms.patterns(" 　 ")
      assert_empty SearchTerms.patterns(nil)
    end

    test 'widths are folded with NFKC and the full-width form is also tried' do
      assert_equal ['%ZUN%', '%ＺＵＮ%'], SearchTerms.patterns('ＺＵＮ').first
      assert_equal ['%1234-56%', '%１２３４－５６%'], SearchTerms.patterns('１２３４－５６').first
      # 半角カナは全角カナにそろえる
      assert_includes SearchTerms.patterns('ﾅｲﾄ').first, '%ナイト%'
    end

    test 'hiragana and katakana both match' do
      patterns = SearchTerms.patterns('ないとおぶナイツ').first

      assert_includes patterns, '%ないとおぶないつ%'
      assert_includes patterns, '%ナイトオブナイツ%'
    end

    test 'any wave dash matches any wave dash and like wildcards are escaped' do
      assert_equal ['%a_b%', '%ａ_ｂ%'], SearchTerms.patterns('a〜b').first
      assert_equal ['%a_b%', '%ａ_ｂ%'], SearchTerms.patterns('a～b').first
      assert_equal ['%100\%\_%', '%１００％＿%'], SearchTerms.patterns('100%_').first
    end
  end
end
