# frozen_string_literal: true

require 'test_helper'

module Scrapers
  class PagedListCollectorTest < ActiveSupport::TestCase
    # URL ごとに、開いた回数に応じたページ（{ total:, urls: } か例外）を返す。最後のページは繰り返す
    class FakeBrowserManager
      attr_reader :visits, :restart_count

      def initialize(pages)
        @pages = pages
        @visits = []
        @restart_count = 0
      end

      def visit(url)
        visits << url
        responses = @pages.fetch(url)
        @current = responses[[visits.count(url), responses.size].min - 1]
        raise @current if @current.is_a?(Exception)
      end

      def clear_network_traffic; end

      def restart
        @restart_count += 1
      end

      def browser = self

      def evaluate(_script) = @current[:total].to_s

      def urls = @current[:urls]
    end

    test 'reads every page and yields each url once across lists' do
      manager = FakeBrowserManager.new(
        'a1' => [{ total: 3, urls: %w[u1 u2] }], 'a2' => [{ total: 3, urls: %w[u3] }],
        'b1' => [{ total: 2, urls: %w[u2 u4] }]
      )

      saved, reports = collect(manager, [list('a'), list('b')])

      assert_equal %w[u1 u2 u3 u4], saved
      assert_equal %w[a1 a2 b1], manager.visits
      assert_equal [30, 52, 96], reports.pluck(:percentage).compact
      assert_equal({ checked_count: 4 }, reports.last)
    end

    test 'reopens a page that shows fewer items than expected' do
      manager = FakeBrowserManager.new(
        'a1' => [{ total: 3, urls: %w[u1] }, { total: 3, urls: %w[u1 u2] }], 'a2' => [{ total: 3, urls: %w[u3] }]
      )

      saved, reports = collect(manager, [list('a')])

      assert_equal %w[u1 u2 u3], saved
      assert_equal %w[a1 a1 a2], manager.visits
      assert(reports.none? { |report| report.key?(:failure_summary) })
    end

    test 'reads the list again when pages overlap and some items slip through' do
      manager = FakeBrowserManager.new(
        'a1' => [{ total: 4, urls: %w[u1 u2] }], 'a2' => [{ total: 4, urls: %w[u2 u3] }, { total: 4, urls: %w[u3 u4] }]
      )

      saved, reports = collect(manager, [list('a')])

      assert_equal %w[u1 u2 u3 u4], saved
      assert_equal %w[a1 a2 a1 a2], manager.visits
      assert(reports.none? { |report| report.key?(:failure_summary) })
    end

    test 'reports the missing count when the list never becomes complete' do
      manager = FakeBrowserManager.new('a1' => [{ total: 4, urls: %w[u1 u2] }], 'a2' => [{ total: 4, urls: %w[u2 u3] }])

      saved, reports = collect(manager, [list('a')])

      assert_equal %w[u1 u2 u3], saved
      assert_equal %w[a1 a2] * PagedListCollector::MAX_PASSES, manager.visits
      assert_equal({ failed_count: 1, failures: [{ record: 'a', error: '4件中3件しか取得できませんでした' }], stopped: false }, reports.last[:failure_summary])
    end

    test 'reports a search that hits its result limit because the rest cannot be checked' do
      manager = FakeBrowserManager.new('a1' => [{ total: 4, urls: %w[u1 u2] }], 'a2' => [{ total: 4, urls: %w[u3 u4] }])

      saved, reports = collect(manager, [list('a', result_limit: 4)])

      assert_equal %w[u1 u2 u3 u4], saved
      assert_equal %w[a1 a2], manager.visits
      summary = reports.last[:failure_summary]
      assert_equal 1, summary[:failed_count]
      assert_equal 'a', summary[:failures].sole[:record]
      assert_includes summary[:failures].sole[:error], '上限の4件'
    end

    test 'accepts a search that is expected to hit its result limit' do
      manager = FakeBrowserManager.new('a1' => [{ total: 4, urls: %w[u1 u2] }], 'a2' => [{ total: 4, urls: %w[u2 u3] }])

      saved, reports = collect(manager, [list('a', result_limit: 4, limit_expected: true)])

      assert_equal %w[u1 u2 u3], saved
      assert_equal %w[a1 a2], manager.visits
      assert(reports.none? { |report| report.key?(:failure_summary) })
    end

    test 'raises when the total cannot be read even after retries' do
      manager = FakeBrowserManager.new('a1' => [{ total: nil, urls: [] }])

      assert_raises(PagedListCollector::IncompletePageError) { collect(manager, [list('a')]) }
      assert_equal 4, manager.visits.size
    end

    test 'accepts an empty list' do
      saved, reports = collect(FakeBrowserManager.new('a1' => [{ total: 0, urls: [] }]), [list('a')])

      assert_empty saved
      assert_equal [{ checked_count: 0 }], reports
    end

    test 'restarts a dead browser and retries the page' do
      manager = FakeBrowserManager.new('a1' => [Ferrum::DeadBrowserError.new, { total: 1, urls: %w[u1] }])

      saved, = collect(manager, [list('a')])

      assert_equal %w[u1], saved
      assert_equal 1, manager.restart_count
    end

    test 'keeps going when one item cannot be saved and reports it' do
      manager = FakeBrowserManager.new('a1' => [{ total: 2, urls: %w[u1 u2] }])
      invalid = JoysoundSong.new.tap(&:validate)

      saved, reports = collect(manager, [list('a')]) { |item| raise ActiveRecord::RecordInvalid, invalid if item[:url] == 'u1' }

      assert_equal %w[u2], saved
      summary = reports.last[:failure_summary]
      assert_equal 1, summary[:failed_count]
      assert_equal 'u1', summary[:failures].sole[:record]
    end

    private

    def list(label, **)
      PagedListCollector::List.new(label:, page_url: ->(page) { "#{label}#{page}" }, **)
    end

    # 保存できた URL と、報告された進捗を返す
    def collect(manager, lists)
      saved = []
      reports = []
      collector = PagedListCollector.new(
        browser_manager: manager,
        page_size: 2,
        read_total: ->(text) { text.presence&.to_i },
        read_items: ->(browser) { browser.urls.map { |url| { url: } } }
      )
      with_singleton_method(PagedListCollector, :sleep, ->(_seconds) {}) do
        collector.collect(lists, progress: ->(**attributes) { reports << attributes }) do |item|
          yield item if block_given?
          saved << item[:url]
        end
      end
      [saved, reports]
    end
  end
end
