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

  # 「一覧へ戻る」は、見ていた行へ戻す。上に留めたヘッダーに隠れず、キーボードの続きもその行から始まる
  test 'the link back to the list returns to the row' do
    Prosopite.pause { 60.times { |i| create_song(title: format('並びの曲 %02d', i)) } }
    visit admin_songs_path
    title, row = page.evaluate_script("[...document.querySelectorAll('a.row-link')].map((link) => [link.textContent.trim(), link.closest('tr').id])[30]")

    click_on title
    assert_selector 'h1', text: title
    click_on '一覧へ戻る'

    assert_active_element "##{row}"
    top = "document.getElementById('#{row}').getBoundingClientRect().top - document.querySelector('.app-header').getBoundingClientRect().bottom"
    assert_in_delta 0, eventually_script(top) { |value| value.abs <= 1 }, 1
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
