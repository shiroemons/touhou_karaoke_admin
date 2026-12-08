require 'test_helper'

class JoysoundPagePreviewTest < ActiveSupport::TestCase
  SONG_PAGE = <<~HTML.freeze
    <html><body>
      <div><h1>VERMILLION <!-- -->EARTH</h1></div>
      <table><tbody>
        <tr><th>歌手名</th><td><a href="/web/search/artist/63072">SOUND HOLIC</a></td></tr>
        <tr><th>作詞</th><td>高橋菜々</td></tr>
        <tr><th>作曲</th><td>ZUN</td></tr>
        <tr><th>編曲</th><td>出さない項目</td></tr>
        <tr><th>関連情報</th><td>東方スペルバブル</td></tr>
      </tbody></table>
      <section id="song-distribution">
        <div data-testid="card-information"><p>VERMILLION EARTH</p><span>曲番号<!-- -->:</span>541232</div>
        <div data-testid="card-information"><p>VERMILLION EARTH 本人映像</p><span>曲番号<!-- -->:</span>541233</div>
      </section>
    </body></html>
  HTML
  ARTIST_PAGE = '<div><div><h1>イオシス/とろ美</h1></div><p>(<!-- -->イオシストロミ<!-- -->)</p></div>'.freeze

  test 'a song page gives its title, its credits and its song numbers' do
    preview = fetch('song', 200, SONG_PAGE)

    assert_predicate preview, :found?
    assert_equal 'VERMILLION EARTH', preview.title
    assert_equal [['歌手名', 'SOUND HOLIC'], %w[作詞 高橋菜々], %w[作曲 ZUN], %w[関連情報 東方スペルバブル], %w[曲番号 541232・541233]], preview.rows
  end

  test 'an artist page gives its name and its reading' do
    preview = fetch('artist', 200, ARTIST_PAGE)

    assert_equal ['イオシス/とろ美', 'イオシストロミ', []], [preview.title, preview.reading, preview.rows]
  end

  test 'a page that is gone is missing, and anything else is a failure' do
    assert_equal :missing, fetch('song', 404, nil).state
    # リダイレクトは追わない
    [301, 302, 403, 500].each { |status| assert_equal :failed, fetch('song', status, nil).state, status }
    assert_equal :failed, fetch('song', 200, '<main>見出しのないページ</main>').state
  end

  test 'a network error is a failure, not an exception' do
    [Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED, OpenSSL::SSL::SSLError, EOFError].each do |error|
      with_singleton_method(JoysoundPagePreview, :fetch_page, ->(_path) { raise error }) do
        assert_equal :failed, JoysoundPagePreview.fetch('song', '1').state, error
      end
    end
  end

  test 'the request goes to the fixed host with the ID only' do
    requested = nil
    with_singleton_method(JoysoundPagePreview, :fetch_page, lambda { |path|
      requested = path
      [404, nil]
    }) { JoysoundPagePreview.fetch('artist', '225045') }

    assert_equal '/web/search/artist/225045', requested
  end

  # 通信の部分。外へは出ず、応答を読むところだけを代役で確かめる
  test 'reading stops when the page is too large or too slow' do
    body = JoysoundPagePreview.send(:read_limited, response_of(%w[前 後]), now + 5)
    assert_equal '前後', body.force_encoding('UTF-8')

    large = response_of(Array.new(3) { 'a' * (JoysoundPagePreview::MAX_BYTES / 2) })
    assert_raises(JoysoundPagePreview::FetchError) { JoysoundPagePreview.send(:read_limited, large, now + 5) }
    assert_raises(JoysoundPagePreview::FetchError) { JoysoundPagePreview.send(:read_limited, response_of(['a']), now - 1) }
  end

  private

  def fetch(kind, status, body)
    with_singleton_method(JoysoundPagePreview, :fetch_page, ->(_path) { [status, body] }) { return JoysoundPagePreview.fetch(kind, '1') }
  end

  def response_of(chunks)
    Object.new.tap { |response| response.define_singleton_method(:read_body) { |&block| chunks.each(&block) } }
  end

  def now
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
