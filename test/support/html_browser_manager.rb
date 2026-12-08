# frozen_string_literal: true

# BrowserManager の代わりに、URL ごとに決めた HTML を返す。pages にない URL は fallback を返す
class HtmlBrowserManager
  attr_reader :visits, :closed

  def initialize(pages, fallback: nil)
    @pages = pages
    @fallback = fallback
    @visits = []
  end

  def with_browser = yield(self)

  def visit(url)
    visits << url
    @document = Nokogiri::HTML(@pages.fetch(url) { @fallback || raise(KeyError, "想定していない URL: #{url}") })
  end

  def browser = self

  def evaluate(_script) = @document.text

  # Ferrum::Node#property("href") は絶対 URL を返す。テストの HTML には絶対 URL を書いておく
  def css(selector)
    @document.css(selector).each do |node|
      node.css('a').each { |link| link.define_singleton_method(:property) { |name| self[name] } }
    end
  end

  def close
    @closed = true
  end
end
