require 'application_system_test_case'

# 一括編集のスモーク：反映していない入力があるまま画面を移ると確かめる → キャンセルで入力が残る → 移動するで移る
class AdminBulkEditTest < ApplicationSystemTestCase
  setup do
    @song = create_song(title: '移動の確認の曲', youtube_url: '')
  end

  test 'leaving with an unapplied input asks first, and cancelling keeps the input' do
    visit admin_karaoke_song_delivery_url_bulk_edit_path
    url_field = find_field("songs[#{@song.id}][youtube_url]")
    url_field.set('https://youtube.example/unapplied')

    find('[data-admin-nav-item="home"]').click
    within('dialog#admin-confirm') do
      assert_text '反映していない入力があります。移動しますか？'
      click_on 'キャンセル'
    end
    assert_no_selector 'dialog#admin-confirm[open]'
    assert_current_path admin_karaoke_song_delivery_url_bulk_edit_path
    assert_equal 'https://youtube.example/unapplied', url_field.value

    find('[data-admin-nav-item="home"]').click
    within('dialog#admin-confirm') { click_on '移動する' }

    assert_current_path admin_root_path
    assert_equal '', @song.reload.youtube_url
  end

  # チェック → 反映 → 確認の「反映する」までを、実際のブラウザで通す（確認のあとの送り直し・離れる確認の止め方・
  # checked_input の往復・2 回目の反映を止める仕組みが、正しい送信を止めていないこと）
  test 'a checked input is applied through the confirmation without asking to leave' do
    visit admin_karaoke_song_delivery_url_bulk_edit_path
    find_field("songs[#{@song.id}][youtube_url]").set('https://youtube.example/applied')

    click_on '変更チェック'
    assert_selector '[data-admin-delivery-url-preview]', text: 'https://youtube.example/applied'

    click_on 'チェック結果を反映'
    within('dialog#admin-confirm') do
      assert_text '配信URLの変更をDBに反映します。'
      click_on '反映する'
    end

    assert_selector '[data-admin-flash="notice"]', text: '更新件数: 1件'
    assert_no_selector 'dialog#admin-confirm[open]'
    assert_equal 'https://youtube.example/applied', @song.reload.youtube_url
  end

  # Cmd+Shift+V の貼り付けを、本物のイベント（keydown → paste）で通す。表の capture の paste がピッカーより先に走り、
  # 1 行目の曲にまとめて入れず、1 行ずつ下の曲へ配ること。候補の一覧を行の数だけ開かないこと
  test 'Cmd+Shift+V on an original song cell gives one line to each song below' do
    %w[赤より紅い夢 上海紅茶館 亡き王女の為のセプテット].each { |title| create_original_song(title:) }
    artist = create_display_artist(name: '貼り付けの確認のアーティスト')
    first = create_song(display_artist: artist, title: 'A 貼り付けの 1 曲目')
    second = create_song(display_artist: artist, title: 'B 貼り付けの 2 曲目')

    visit admin_karaoke_song_bulk_edit_path(q: '貼り付けの')
    first_cell = find("input[aria-label='#{first.title}の原曲を検索']")
    execute_script(<<~JS, first_cell)
      const cell = arguments[0]
      cell.focus()
      cell.dispatchEvent(new KeyboardEvent("keydown", { key: "V", metaKey: true, shiftKey: true, bubbles: true }))
      const data = new DataTransfer()
      data.setData("text/plain", "赤より紅い夢\\n亡き王女の為のセプテット / 上海紅茶館\\n")
      cell.dispatchEvent(new ClipboardEvent("paste", { clipboardData: data, bubbles: true, cancelable: true }))
    JS

    assert_selector "input[name='songs[#{first.id}][original_songs]'][value='赤より紅い夢']", visible: :all
    assert_selector "input[name='songs[#{second.id}][original_songs]'][value='亡き王女の為のセプテット/上海紅茶館']", visible: :all
    assert_selector '[data-admin-bulk-paste-status]', text: '2行に貼り付けました。'
    assert_no_selector '[data-admin-original-song-options]:not([hidden])'
  end

  test 'without a change, or after putting the value back, the page leaves without asking' do
    visit admin_karaoke_song_delivery_url_bulk_edit_path
    url_field = find_field("songs[#{@song.id}][youtube_url]")
    url_field.set('https://youtube.example/typed')
    url_field.set('')

    find('[data-admin-nav-item="home"]').click

    assert_current_path admin_root_path
    assert_no_selector 'dialog#admin-confirm[open]'
  end
end
