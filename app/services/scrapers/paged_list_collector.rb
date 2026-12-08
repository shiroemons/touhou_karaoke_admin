# frozen_string_literal: true

module Scrapers
  # ページ番号で開ける一覧を最後まで読み、サイトが表示する総件数ぶんの URL がそろうまで読み直す。
  # 描画の遅れやページ間の並びの揺れで、1 回読んだだけでは抜けることがあるため。
  # 読み直してもそろわない件数は、実行記録に「一部失敗」として残す（黙って完了にしない）
  class PagedListCollector
    include Retryable

    MAX_PASSES = 3

    # 総件数を読めない、または表示された件数が足りないページ
    class IncompletePageError < StandardError; end

    # page_url はページ番号を受け取って URL を返す。result_limit は検索結果の表示上限で、上限に達した一覧は
    # 全件を表示できず、総件数と照合できない。ほかの一覧で補う前提なら limit_expected を付ける（付けなければ一部失敗にする）
    List = Data.define(:label, :page_url, :result_limit, :limit_expected) do
      def initialize(label:, page_url:, result_limit: nil, limit_expected: false) = super

      def limited?(total) = result_limit.present? && total >= result_limit
    end

    # read_total はページの本文から総件数を返す（読めなければ nil）。read_items はブラウザから { url: } を含む Hash の配列を返す
    def initialize(browser_manager:, page_size:, read_total:, read_items:)
      @browser_manager = browser_manager
      @page_size = page_size
      @read_total = read_total
      @read_items = read_items
    end

    # 見つけた項目を URL ごとに 1 回だけ yield する。
    # 取りこぼしや保存の失敗があれば、実行記録に残すのと同じ集計を返す（なければ nil）
    def collect(lists, progress: nil, status: "外部サイト取得中", range: 8..96, &save)
      @seen_urls = Set.new
      @failures = []
      @failed_count = 0

      lists.each_with_index do |list, index|
        on_page = lambda do |page, total_pages|
          position = (index + (page.to_f / total_pages)) / lists.size
          Admin::ProgressReporter.report(
            progress:,
            percentage: (range.begin + ((range.end - range.begin) * position)).floor,
            status:,
            label: "#{list.label}の#{page}/#{total_pages}ページ目を取得しました",
            detail: "処理済み: #{@seen_urls.size}件",
            current: page,
            total: total_pages
          )
        end
        collect_list(list, on_page, &save)
      end

      report_result(progress)
    end

    private

    attr_reader :browser_manager, :page_size, :read_total, :read_items

    def collect_list(list, on_page, &)
      list_urls = Set.new
      total = 0

      finished = (1..MAX_PASSES).any? do |pass|
        total = read_pages(list, on_page) do |items|
          list_urls.merge(items.pluck(:url))
          save_new_items(items, &)
        end
        next true if list.limited?(total) || list_urls.size >= total

        Rails.logger.warn("#{list.label}: #{total}件中#{list_urls.size}件しか読めませんでした（#{pass}/#{MAX_PASSES}回目）")
        false
      end

      if !finished
        add_failure(list.label, "#{total}件中#{list_urls.size}件しか取得できませんでした", count: total - list_urls.size)
      elsif list.limited?(total) && !list.limit_expected
        add_failure(list.label, "検索結果が上限の#{list.result_limit}件に達し、全件を確認できません。検索語の見直しが必要です")
      end
    end

    # 一覧の総件数を返す
    def read_pages(list, on_page)
      total, items = load_page(list, 1)
      total_pages = (total / page_size.to_f).ceil

      (1..total_pages).each do |page|
        _total, items = load_page(list, page) if page > 1
        yield items
        on_page.call(page, total_pages)
      end

      total
    end

    def load_page(list, page)
      url = list.page_url.call(page)
      total = items = nil

      with_retry(errors: RETRYABLE_ERRORS + [IncompletePageError], on_retry: method(:recover_browser)) do
        total = items = nil
        # 永続ブラウザは開いたページすべての通信を記録し続けるので、開く前に消す
        browser_manager.clear_network_traffic
        browser_manager.visit(url)
        total = read_total.call(browser_manager.browser.evaluate("document.body.innerText").to_s)
        raise IncompletePageError, "#{list.label}の総件数を読み取れません: #{url}" unless total

        items = read_items.call(browser_manager.browser)
        expected = (total - ((page - 1) * page_size)).clamp(0, page_size)
        raise IncompletePageError, "#{list.label}の#{page}ページ目が#{expected}件中#{items.size}件です: #{url}" if items.size < expected
      end

      [total, items]
    rescue IncompletePageError
      # 総件数も読めないなら、サイトの作りが変わったか止まっている。件数が足りないだけなら読めた分で進め、一覧の読み直しで補う
      raise unless total

      [total, items]
    end

    def recover_browser(error, _retry_count)
      browser_manager.restart if error.is_a?(Ferrum::DeadBrowserError)
    end

    # 項目ごとに検索と検証をして保存する独立した書き込みで、N+1 の是正対象ではないため、検出を一時停止する
    def save_new_items(items, &)
      new_items = items.select { |item| @seen_urls.add?(item.fetch(:url)) }
      NPlusOneDetection.pause { new_items.each { |item| save_item(item, &) } }
    end

    # 1 件が保存できなくても、残りの項目は取り込む
    def save_item(item)
      yield item
    rescue ActiveRecord::RecordInvalid => e
      add_failure(item.fetch(:url), e.message)
    end

    def add_failure(record, error, count: 1)
      Rails.logger.error("一覧の取得に失敗しました: #{record} #{error}")
      @failed_count += count
      @failures << { record:, error: }
    end

    def report_result(progress)
      failure_summary = { failed_count: @failed_count, failures: @failures, stopped: false } if @failures.any?
      Admin::ProgressReporter.report(progress:, checked_count: @seen_urls.size, **{ failure_summary: }.compact)
      failure_summary
    end
  end
end
