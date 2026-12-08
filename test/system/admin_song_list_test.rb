require 'application_system_test_case'

# 配信曲の一覧のスモーク：打つと結果の枠だけが変わる → 条件を足す → 詳細 → 一覧へ戻ると同じ条件
class AdminSongListTest < ApplicationSystemTestCase
  setup do
    artist = create_display_artist(name: '検索のアーティスト')
    @target = create_song(display_artist: artist, title: '紅楼夢の曲', song_number: '1111-22')
    @other = create_song(display_artist: artist, title: '別の曲')
    @target_linked = create_song(display_artist: artist, title: '紅楼夢の紐付け済み')
    @target_linked.original_songs << create_original_song(title: '赤より紅い夢')
  end

  test 'typing narrows the results in place, and the conditions survive a visit to the detail' do
    visit admin_songs_path
    assert_text @other.title
    # 画面全体を読み直していないことを確かめる印
    page.execute_script('window.__adminListMarker = true')

    find('#admin-search-q').send_keys('紅楼夢')

    assert_no_text @other.title
    assert_text @target.title
    assert_current_path(/q=/)
    assert page.evaluate_script('window.__adminListMarker === true')

    # 条件を足しても、打った語はそのまま。押すのは一覧の上のチップ（行の未紐付けのリンクも title に同じ語を持つので、名前では 1 つに決まらない）
    find('button[data-admin-chip="原曲未紐付け"]').click
    assert_no_text @target_linked.title
    assert_text @target.title
    assert_field 'admin-search-q', with: '紅楼夢'
    assert page.evaluate_script('window.__adminListMarker === true')

    click_on @target.title
    assert_selector 'h1', text: @target.title

    click_on '一覧へ戻る'
    assert_field 'admin-search-q', with: '紅楼夢'
    assert_selector 'button[aria-pressed="true"][data-admin-chip="原曲未紐付け"]'
    assert_text @target.title
    assert_no_text @other.title
  end

  test 'removing the search chip empties the search box' do
    visit admin_songs_path(q: '紅楼夢')
    assert_no_text @other.title

    find('[data-admin-active-condition="検索語: 紅楼夢"]').click

    assert_text @other.title
    assert_field 'admin-search-q', with: ''
  end

  # 結果の枠の移動は履歴に積む。枠の応答に本体と同じ追跡アセットがないと、Turbo がそのページを閉じるまでスクロールの処理を止めてしまう
  test 'after the results change, a detail opens at its top and back returns to the same place in the list' do
    Prosopite.pause { 60.times { |i| create_song(title: format('並びの曲 %02d', i)) } }
    page.driver.browser.manage.window.resize_to(375, 812)
    visit admin_songs_path

    # Turbo は枠を描いたあとに、履歴に積むための移動を 1 回走らせる。その前に次の移動を始めると取り消されるので、終わるのを待つ
    after_turbo_load { find('button[data-admin-chip="原曲未紐付け"]').click }
    assert_selector 'button[aria-pressed="true"][data-admin-chip="原曲未紐付け"]'
    # 枠の移動を履歴に積んでも、本体の題名と meta はそのまま
    assert_title '配信曲 | 東方カラオケ管理'
    assert_selector 'head meta[name="viewport"]', visible: :all

    page.execute_script("document.querySelectorAll('a.row-link')[30].scrollIntoView({ block: 'center' })")
    list_position = page.evaluate_script('window.scrollY')
    assert_operator list_position, :>, 0
    title = page.evaluate_script("document.querySelectorAll('a.row-link')[30].textContent")
    page.execute_script("document.querySelectorAll('a.row-link')[30].click()")

    assert_selector 'h1', text: title
    assert_scroll_position 0

    page.go_back
    assert_selector 'button[aria-pressed="true"][data-admin-chip="原曲未紐付け"]'
    assert_scroll_position list_position
  end

  # 「一覧へ戻る」は、見ていた行へ戻す。上に留めたヘッダーと表の見出しに隠れず、キーボードの続きもその行から始まる
  test 'the link back to the list returns to the row' do
    Prosopite.pause { 60.times { |i| create_song(title: format('並びの曲 %02d', i)) } }
    visit admin_songs_path
    title, row = page.evaluate_script("[...document.querySelectorAll('a.row-link')].map((link) => [link.textContent.trim(), link.closest('tr').id])[15]")

    click_on title
    assert_selector 'h1', text: title
    click_on '一覧へ戻る'

    assert_active_element "##{row}"
    top = "document.getElementById('#{row}').getBoundingClientRect().top - document.querySelector('.record-table th').getBoundingClientRect().bottom"
    assert_in_delta 0, eventually_script(top) { |value| value.abs <= 1 }, 1
    assert_operator page.evaluate_script("document.querySelector('.record-table th').getBoundingClientRect().top"), :>=, 47
  end

  # 検索のボタンは見た目だけ隠してある。キーボードで来たときは見えて、押せる
  test 'the search button appears when the keyboard reaches it' do
    visit admin_songs_path
    width = "document.querySelector('[role=\"search\"] button[type=\"submit\"]').offsetWidth"
    assert_equal 1, page.evaluate_script(width)

    find('#admin-search-q').send_keys(:tab)

    assert_active_element '[role="search"] button[type="submit"]'
    assert_operator page.evaluate_script(width), :>, 24
  end

  # 「連続」は下まで読むと続きを足す。読んだ範囲は URL に残るので、詳細を見て戻っても同じところから続けられる
  test 'the continuous list reads on at the bottom, and back returns to the same rows' do
    Prosopite.pause { 130.times { |i| create_song(title: format('並びの曲 %03d', i)) } }
    visit admin_songs_path
    after_turbo_load { find('button[data-admin-paging="continuous"]').click }
    assert_selector 'button[aria-pressed="true"][data-admin-paging="continuous"]'

    read_to_the_end
    assert_selector 'tr[data-admin-record]', count: 133
    assert_current_path(/through=3/)

    page.execute_script("document.querySelectorAll('a.row-link')[110].scrollIntoView({ block: 'center' })")
    list_position = page.evaluate_script('window.scrollY')
    title = page.evaluate_script("document.querySelectorAll('a.row-link')[110].textContent.trim()")
    page.execute_script("document.querySelectorAll('a.row-link')[110].click()")
    assert_selector 'h1', text: title

    page.go_back
    assert_selector 'tr[data-admin-record]', count: 133
    assert_scroll_position list_position
  end

  test 'a failed continuation waits for the retry button' do
    Prosopite.pause { 60.times { |i| create_song(title: format('並びの曲 %02d', i)) } }
    visit admin_songs_path
    # 続きの要求だけを失敗させる
    page.execute_script(<<~JS)
      const original = window.fetch
      window.__adminContinuations = 0
      window.fetch = (url, options) => {
        if (!options?.headers?.["X-Admin-List-Continuation"]) return original(url, options)
        window.__adminContinuations += 1
        return window.__adminContinuations === 1 ? Promise.reject(new TypeError("offline")) : original(url, options)
      }
    JS
    after_turbo_load { find('button[data-admin-paging="continuous"]').click }
    page.execute_script('window.scrollTo(0, document.documentElement.scrollHeight)')

    assert_text '続きを読み込めませんでした'
    assert_equal 1, page.evaluate_script('window.__adminContinuations')
    click_on 'もう一度'

    assert_selector 'tr[data-admin-record]', count: 63
    assert_text '最後まで読み込みました'
  end

  # 絞り込みの応答を待つ間に下まで来ても、前の条件の続きを、新しい表に足さない
  test 'rows of the old conditions are never added to the new results' do
    Prosopite.pause do
      60.times { |i| create_song(title: format('並びの曲 %02d', i)) }
      60.times { |i| create_song(display_artist: @target.display_artist, title: format('紐付け済みの曲 %02d', i)).original_songs << @target_linked.original_songs.first }
    end
    visit admin_songs_path
    after_turbo_load { find('button[data-admin-paging="continuous"]').click }
    # 枠の応答を遅らせ、その間に下まで動かしてから、「続きを読み込む」も押す
    page.execute_script(<<~JS)
      const original = window.fetch
      window.fetch = async (url, options) => {
        if (String(url).includes("original_link") && !options?.headers?.["X-Admin-List-Continuation"]) await new Promise((resolve) => setTimeout(resolve, 600))
        else await new Promise((resolve) => setTimeout(resolve, 900))
        return original(url, options)
      }
      document.querySelector('[data-admin-chip="原曲未紐付け"]').click()
      setTimeout(() => window.scrollTo(0, document.documentElement.scrollHeight), 100)
      setTimeout(() => document.querySelector('[data-continuous-list-target="more"]').click(), 300)
    JS

    assert_selector 'button[aria-pressed="true"][data-admin-chip="原曲未紐付け"]'
    read_to_the_end
    assert_selector 'tr[data-admin-record]', count: 62
    assert_no_text '紐付け済みの曲'
    assert_current_path(/original_link/)
  end

  # 表の見出しは上に留まるので、下まで読んでから並べ替えられる
  test 'sorting from the middle of the list shows the first row, and back returns to the middle' do
    Prosopite.pause { 60.times { |i| create_song(title: format('並びの曲 %02d', i)) } }
    page.driver.browser.manage.window.resize_to(1400, 900)
    visit admin_songs_path
    page.execute_script('window.scrollTo(0, 900)')
    assert_scroll_position 900

    after_turbo_load { find('button[data-admin-sort="title"]').click }
    gap = "document.querySelector('tr[data-admin-record]').getBoundingClientRect().top - document.querySelector('.record-table th').getBoundingClientRect().bottom"
    assert_in_delta 0, eventually_script(gap) { |value| value.abs <= 1 }, 1

    page.go_back
    assert_scroll_position 900
  end

  test 'a chip or a sort pressed from the keyboard keeps the focus after the results change' do
    visit admin_songs_path

    find('[data-admin-chip="原曲未紐付け"]').send_keys(:enter)
    assert_selector 'button[aria-pressed="true"][data-admin-chip="原曲未紐付け"]'
    assert_active_element '[data-admin-chip="原曲未紐付け"]'

    find('button[data-admin-sort="title"]').send_keys(:enter)
    assert_selector 'th[aria-sort="ascending"] button[data-admin-sort="title"]'
    assert_active_element 'button[data-admin-sort="title"]'
  end

  test 'the slash key moves to the list search' do
    visit admin_songs_path

    find('body').send_keys('/')

    assert_equal 'admin-search-q', page.evaluate_script('document.activeElement.id')
  end

  test 'the list fits a phone screen with only the main columns' do
    page.driver.browser.manage.window.resize_to(375, 812)
    visit admin_songs_path

    assert_text @target.title
    assert_equal false, page.evaluate_script('document.documentElement.scrollWidth > window.innerWidth')
    assert_no_selector 'th', text: '追加日'
    assert_selector 'th', text: '原曲'
    # 曲番号の列は隠れるが、タイトルの 2 行目に出る（曲番号で探したときに確かめられるように）
    assert_selector '[data-admin-song-number]', text: '1111-22'
  end

  # 「＋条件」は、幅によって画面の右端の近くに来る
  test 'the more-conditions menu stays inside the window' do
    visit admin_songs_path
    [820, 1024, 1300, 1440].each do |width|
      page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width:, height: 900, deviceScaleFactor: 1, mobile: false)
      find('[data-admin-more-filters] summary').click
      over = "document.querySelector('[data-admin-more-filters] .dropdown-content').getBoundingClientRect().right - document.documentElement.clientWidth"
      assert_operator eventually_script(over) { |value| value <= 0 }, :<=, 0, "#{width}px"
      find('[data-admin-more-filters] summary').click
    end
  end

  # スマホの「＋条件」は画面の下から出るシート。閉じるボタン・Esc・外を押すで閉じ、ボタンと Esc は「＋条件」へフォーカスを戻す
  test 'the more-conditions sheet closes from its close button, Escape and a tap outside' do
    page.driver.browser.manage.window.resize_to(375, 812)
    visit admin_songs_path
    more = find('[data-admin-more-filters] summary')

    more.click
    within('[data-admin-more-filters]') { assert_text '条件を足す' }
    find('[data-admin-more-filters] button[aria-label="閉じる"]').click
    assert_no_selector '[data-admin-more-filters][open]'
    assert_active_element '[data-admin-more-filters] summary'

    more.click
    assert_selector '[data-admin-more-filters][open]'
    find('[data-admin-more-filters] .menu button', match: :first).send_keys(:escape)
    assert_no_selector '[data-admin-more-filters][open]'
    assert_active_element '[data-admin-more-filters] summary'

    more.click
    assert_selector '[data-admin-more-filters][open]'
    find('h1').click
    assert_no_selector '[data-admin-more-filters][open]'
  end

  private

  def read_to_the_end
    finished = eventually_script(<<~JS, &:itself)
      (window.scrollTo(0, document.documentElement.scrollHeight), !!document.querySelector('[data-admin-list-end]'))
    JS
    assert finished, 'the list should be read to the end'
    page.execute_script('window.scrollTo(0, 0)')
  end

  # スクロールは描画の後に動くので、待ちながら確かめる（1px のずれは許す）
  def assert_scroll_position(expected)
    actual = eventually_script('window.scrollY') { |value| (value - expected).abs <= 1 }
    assert_in_delta expected, actual, 1
  end

  # フォーカスは枠の読み込みの後に戻るので、待ちながら確かめる
  def assert_active_element(selector)
    script = "document.activeElement && document.activeElement.matches(#{selector.to_json})"
    assert eventually_script(script, &:itself), "#{selector} should have the focus"
  end

  def after_turbo_load
    page.execute_script("window.__adminTurboLoaded = false; document.addEventListener('turbo:load', () => { window.__adminTurboLoaded = true }, { once: true })")
    yield
    assert eventually_script('window.__adminTurboLoaded', &:itself), 'the visit should finish'
  end

  def eventually_script(script)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + Capybara.default_max_wait_time
    loop do
      value = page.evaluate_script(script)
      return value if yield(value) || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      sleep 0.05
    end
  end
end
