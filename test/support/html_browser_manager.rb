# frozen_string_literal: true

# BrowserManager の代わりに、URL ごとに決めた HTML を返す。pages にない URL は fallback を返す。
# HTML の配列を渡すと、開くたびに次の HTML を返す（最後の HTML は繰り返す）。redirects は、開くと別の URL へ移る URL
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
    visits << url
    @current_url = @redirects.fetch(url, url)
    responses = Array(@pages.fetch(url) { @fallback || raise(KeyError, "想定していない URL: #{url}") })
    @document = Nokogiri::HTML(responses[[visits.count(url), responses.size].min - 1])
  end

  def clear_network_traffic; end

  def persistent? = false

  def browser = self

  def evaluate(_script) = @document.text

  # Ferrum::Node#property("href") は絶対 URL を返す。テストの HTML には絶対 URL を書いておく
  def css(selector)
    @document.css(selector).each do |node|
      [node, *node.css('a')].each { |link| link.define_singleton_method(:property) { |name| self[name] } }
    end
  end

  def find_all(selector) = css(selector)

  def find(selector) = css(selector).first

  def at_css(selector) = find(selector)

  def close
    @closed = true
  end
end
