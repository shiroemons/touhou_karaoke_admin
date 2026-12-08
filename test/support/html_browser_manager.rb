# frozen_string_literal: true

# BrowserManager の代わりに、URL ごとに決めた HTML を返す。pages にない URL は fallback を返す。
# HTML の配列を渡すと、開くたびに次の HTML を返す（最後の HTML は繰り返す）。redirects は、開くと別の URL へ移る URL。
# HTML の代わりに例外を渡すと、開いたときにその例外を上げる。DeadBrowserError のあとは、close か restart をするまで開けない
class HtmlBrowserManager
  attr_reader :visits, :closed, :current_url

  def initialize(pages, fallback: nil, redirects: {})
    @pages = pages
    @fallback = fallback
    @redirects = redirects
    @visits = []
  end

  def with_browser = yield(self)

  def visit(url)
    raise Ferrum::DeadBrowserError if @dead

    visits << url
    @current_url = @redirects.fetch(url, url)
    responses = Array(@pages.fetch(url) { @fallback || raise(KeyError, "想定していない URL: #{url}") })
    response = responses[[visits.count(url), responses.size].min - 1]
    @dead = response.is_a?(Ferrum::DeadBrowserError)
    raise response if response.is_a?(Exception)

    @document = Nokogiri::HTML(response)
  end

  def clear_network_traffic; end

  def persistent? = false

  def browser = self

  # with_browser に渡されたブラウザを直接操作する処理のための、Ferrum::Browser と同じ名前の入口
  def go_to!(url) = visit(url)

  def network = self

  def wait_idle(interval:); end

  def evaluate(_script) = @document.text

  # Ferrum::Node#property("href") は絶対 URL を返す。テストの HTML には絶対 URL を書いておく。
  # Ferrum::Node#attribute は文字列を返すが、Nokogiri は属性のオブジェクトを返すので、合わせる
  def css(selector)
    @document.css(selector).each do |node|
      [node, *node.css('a')].each do |link|
        link.define_singleton_method(:property) { |name| self[name] }
        link.define_singleton_method(:attribute) { |name| self[name] }
      end
    end
  end

  def find_all(selector) = css(selector)

  def find(selector) = css(selector).first

  def at_css(selector) = find(selector)

  def close
    @dead = false
    @closed = true
  end

  def restart
    @dead = false
  end

  def quit = close
end
