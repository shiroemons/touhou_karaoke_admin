require 'application_system_test_case'

# アーティストの一覧で行を選び、サークルをまとめて付けるところを、実際のブラウザで通す
class AdminBulkCirclesTest < ApplicationSystemTestCase
  test 'the chosen artists get a new circle without leaving the list' do
    artists = %w[一 二 三].map { |name| create_display_artist(name: "まとめて検証 #{name}") }
    visit admin_display_artists_path(q: 'まとめて検証')
    assert_no_selector '.selection-bar'

    choose_row(artists[0])
    choose_row(artists[1])
    within('.selection-bar') do
      assert_text '2件を選択中'
      click_on 'サークルを付ける'
    end

    within('dialog#admin-bulk-dialog[open]') do
      assert_text '付けるアーティスト（2件）'
      assert_selector 'li', text: 'まとめて検証 一'
      assert_no_selector 'li', text: 'まとめて検証 三'

      # サークルを選ばずに押すと、開いたまま理由を出す
      click_on 'サークルを付ける'
      assert_selector '#admin-bulk-error', text: '付けるサークルを、候補から選んでください。'

      fill_in 'admin-circle-search', with: 'まとめて検証のサークル'
      find('[role=option]', text: '「まとめて検証のサークル」を新しいサークルとして追加').click
      click_on 'サークルを付ける（新しいサークル 1 件を作成）'
    end

    assert_no_selector 'dialog#admin-bulk-dialog[open]'
    assert_selector '[data-admin-toast]', text: '2件のアーティストに「まとめて検証のサークル」を付けました。'
    assert_selector '[data-admin-circles="1"]', text: 'まとめて検証のサークル', count: 2
    # 済んだら選択は消える。一覧の条件はそのまま
    assert_no_selector '.selection-bar'
    assert_no_selector 'tr[data-admin-record] input:checked'
    assert_current_path admin_display_artists_path(q: 'まとめて検証')
    assert_equal artists.first(2).map(&:id).sort, Circle.find_by!(name: 'まとめて検証のサークル').display_artists.ids.sort
  end

  test 'the header checkbox chooses every row, and new results start with nothing chosen' do
    2.times { |i| create_display_artist(name: "まとめて検証 #{i}", karaoke_type: 'JOYSOUND') }
    visit admin_display_artists_path(q: 'まとめて検証')

    find('th.select-cell label').click
    assert_selector '.selection-bar', text: '2件を選択中'
    assert_selector 'tr[data-admin-record] input:checked', count: 2

    # 見えなくなった行を、選んだままにしない
    find('button[data-admin-segment="JOYSOUND"]').click
    assert_selector 'button[aria-pressed="true"][data-admin-segment="JOYSOUND"]'
    assert_no_selector '.selection-bar'

    find('th.select-cell label').click
    click_on '選択解除'
    assert_no_selector '.selection-bar'
    assert_no_selector 'tr[data-admin-record] input:checked'
  end

  # 保存したあとの読み直し（morph）は少し遅れて届く。その間に始めた次の作業を消さない
  test 'a page refresh keeps the rows chosen, the dialog open and the text being typed' do
    artist, other = %w[一 二].map { |name| create_display_artist(name: "まとめて検証 #{name}") }
    visit admin_display_artists_path

    choose_row(artist)
    refresh_page
    assert_selector '.selection-bar', text: '1件を選択中'
    assert_selector "tr[data-admin-record='#{artist.id}'] input:checked"

    within('.selection-bar') { click_on 'サークルを付ける' }
    assert_selector 'dialog#admin-bulk-dialog[open]'
    refresh_page
    within('dialog#admin-bulk-dialog[open]') { click_on 'キャンセル' }
    # ダイアログが中途半端に閉じると、ページ全体が押せなくなる
    choose_row(other)
    assert_selector '.selection-bar', text: '2件を選択中'

    page.execute_script("const q = document.querySelector('#admin-search-q'); q.focus(); q.value = 'まとめ'")
    refresh_page
    assert_field 'admin-search-q', with: 'まとめ'
  end

  test 'a lost connection and a server error are told in the dialog, and nothing chosen is lost' do
    artist = create_display_artist(name: 'まとめて検証 一')
    Circle.create!(name: 'まとめて検証のサークル')
    visit admin_display_artists_path(q: 'まとめて検証')
    choose_row(artist)
    within('.selection-bar') { click_on 'サークルを付ける' }
    within('dialog#admin-bulk-dialog[open]') do
      # CI の DB には初期データのサークルがあり、検索しないと候補の先頭に出ない
      fill_in 'admin-circle-search', with: 'まとめて検証のサークル'
      find('[role=option]', text: 'まとめて検証のサークル').click

      ["Promise.reject(new TypeError('offline'))", "Promise.resolve(new Response('<h1>error</h1>', { status: 500, headers: { 'Content-Type': 'text/html' } }))"].each do |response|
        fail_next_post(response)
        click_on 'サークルを付ける'
        assert_selector '#admin-bulk-error', text: '付けられたか確かめられませんでした。'
        assert_selector '[data-circle-picker-chip]', text: 'まとめて検証のサークル'
        assert_button 'キャンセル', disabled: false
      end

      click_on 'サークルを付ける'
    end

    assert_selector '[data-admin-toast]', text: '1件のアーティストに「まとめて検証のサークル」を付けました。'
    assert_equal ['まとめて検証のサークル'], artist.reload.circles.map(&:name)
  end

  # チェックの上の Enter は、ブラウザに任せるとフォームを送ってしまう
  test 'enter on a row checkbox opens the dialog instead of sending the form' do
    artist = create_display_artist(name: 'まとめて検証 一')
    visit admin_display_artists_path(q: 'まとめて検証')
    checkbox = find("tr[data-admin-record='#{artist.id}'] .select-cell input")
    page.execute_script("document.addEventListener('submit', () => { document.documentElement.dataset.submitted = 'true' }, true)")

    checkbox.send_keys(:enter)
    assert_no_selector 'dialog#admin-bulk-dialog[open]'

    checkbox.send_keys(:space)
    assert_selector '.selection-bar', text: '1件を選択中'
    checkbox.send_keys(:enter)
    within('dialog#admin-bulk-dialog[open]') do
      assert_selector '#admin-bulk-error', exact_text: '', visible: :all
      click_on 'キャンセル'
    end
    assert_no_selector 'html[data-submitted]'

    # 選択を解除すると、バーにあったフォーカスは最後に選んだ行へ戻る
    click_on '選択解除'
    assert_equal artist.id, page.evaluate_script('document.activeElement.value')
    assert_empty artist.reload.circles
  end

  # 送っている間は、押したボタンが無効になってフォーカスが外れる。ブラウザは、続けて押した 2 回目の Esc では cancel を止めさせない
  test 'escape does not close the dialog while the form is being sent' do
    artist = create_display_artist(name: 'まとめて検証 一')
    visit admin_display_artists_path(q: 'まとめて検証')
    choose_row(artist)
    within('.selection-bar') { click_on 'サークルを付ける' }
    fail_next_post("new Promise((resolve) => { window.answer = () => resolve(new Response('', { status: 500 })) })")
    within('dialog#admin-bulk-dialog[open]') do
      click_on 'サークルを付ける'
      assert_button 'キャンセル', disabled: true
    end

    3.times { page.driver.browser.action.send_keys(:escape).perform }
    assert_selector 'dialog#admin-bulk-dialog[open]'

    page.execute_script('window.answer()')
    assert_selector '#admin-bulk-error', text: '付けられたか確かめられませんでした。'
    within('dialog#admin-bulk-dialog[open]') { click_on 'キャンセル' }
    assert_no_selector 'dialog#admin-bulk-dialog[open]'
  end

  test 'a held enter key does not choose a circle' do
    artist = create_display_artist(name: 'まとめて検証 一')
    Circle.create!(name: 'まとめて検証のサークル')
    visit admin_display_artists_path(q: 'まとめて検証')
    choose_row(artist)
    within('.selection-bar') { click_on 'サークルを付ける' }
    fill_in 'admin-circle-search', with: 'まとめて検証のサークル'
    assert_selector '[role=option]', text: 'まとめて検証のサークル'

    page.execute_script("document.querySelector('#admin-circle-search').dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', repeat: true, bubbles: true, cancelable: true }))")
    assert_no_selector '[data-circle-picker-chip]'
    find_by_id('admin-circle-search').send_keys(:enter)
    assert_selector '[data-circle-picker-chip]', text: 'まとめて検証のサークル'
  end

  private

  # 行を押すと詳細へ移るので、チェックのセルだけが選択になることも確かめている
  def choose_row(artist)
    find("tr[data-admin-record='#{artist.id}'] .select-cell label").click
  end

  # ダイアログで保存したあとに、サーバーが返すのと同じ読み直し
  def refresh_page
    page.execute_script(<<~JS)
      delete document.documentElement.dataset.morphed
      document.addEventListener('turbo:morph', () => { document.documentElement.dataset.morphed = 'true' }, { once: true })
      document.body.insertAdjacentHTML('beforeend', '<turbo-stream action="refresh" method="morph" scroll="preserve"></turbo-stream>')
    JS
    assert_selector 'html[data-morphed]'
  end

  def fail_next_post(response)
    page.execute_script(<<~JS)
      const original = window.fetch
      window.fetch = (url, options = {}) => {
        if ((options.method || 'GET').toUpperCase() === 'GET') return original(url, options)

        window.fetch = original
        return #{response}
      }
    JS
  end
end
