require 'application_system_test_case'

# 詳細ページの編集ボタンを、実際のブラウザで通す（ダイアログで開く → 入力 → 閉じる・保存 → 詳細がその場で読み直される）。
# 閉じる前の確認・フォーカス・スクロールは、ブラウザの <dialog> と Turbo の動きなので、ここでしか確かめられない
class AdminEditDialogTest < ApplicationSystemTestCase
  YOUTUBE_URL = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ'.freeze
  TOAST_REGION = "##{Admin::UiHelper::TOAST_REGION}".freeze

  test 'the song external links open in a dialog, keep the typed value on a cancelled close and save in place' do
    song = create_song(title: 'ダイアログ検証の曲')

    visit admin_song_path(song)
    detail_path = current_path
    click_on '外部リンクを編集'

    # ページは移らず、ダイアログが開いて、最初の入力欄（YouTube URL）にフォーカスが当たる。見出しは押したボタンと同じ文言
    assert_selector 'dialog#admin-edit-dialog[open] h1#admin-edit-dialog-title', text: '外部リンクを編集'
    assert_selector 'dialog#admin-edit-dialog[open] p#admin-edit-dialog-record', text: /ダイアログ検証の曲/
    assert_selector '#song_youtube_url:focus'
    assert_equal detail_path, current_path

    fill_in 'song_youtube_url', with: YOUTUBE_URL
    page.send_keys(:escape)

    # 入れた値があるので、閉じる前に確かめる。やめると、編集のダイアログは開いたままで値も残る
    within('dialog#admin-confirm[open]') do
      assert_text '保存していない入力があります。閉じますか？'
      click_on 'キャンセル'
    end
    assert_no_selector 'dialog#admin-confirm[open]'
    assert_selector 'dialog#admin-edit-dialog[open]'
    assert_field 'song_youtube_url', with: YOUTUBE_URL

    within('dialog#admin-edit-dialog') { click_on '保存' }

    assert_no_selector 'dialog#admin-edit-dialog[open]'
    assert_equal detail_path, current_path
    # 読み直し（morph）が済んでも、通知（トースト）は消えない。ページの先頭の通知（flash）には出さない
    assert_selector '[data-admin-detail-services="1"] a', text: YOUTUBE_URL
    assert_selector "#{TOAST_REGION}:popover-open [data-admin-toast='notice']", text: /を更新しました。/
    assert_no_selector '[data-admin-flash]'
    assert_equal YOUTUBE_URL, song.reload.youtube_url

    # 閉じるボタンで消すと、置き場も閉じる
    find("#{TOAST_REGION} button[aria-label='通知を閉じる']").click
    assert_no_selector '[data-admin-toast]'
    assert_no_selector "#{TOAST_REGION}:popover-open"
  end

  test 'closing the dialog without changes does not ask for confirmation' do
    song = create_song(title: '変えない曲')

    visit admin_song_path(song)
    click_on '外部リンクを編集'
    assert_selector 'dialog#admin-edit-dialog[open] form'

    within('dialog#admin-edit-dialog') { click_on 'キャンセル' }

    assert_no_selector 'dialog#admin-edit-dialog[open]'
    assert_no_selector 'dialog#admin-confirm[open]'
  end

  test 'a refused save keeps the dialog open with the error summary' do
    Circle.create!(name: '先にあるサークル')
    circle = Circle.create!(name: '改名したいサークル')

    visit admin_circle_path(circle)
    click_on '名前を編集'
    fill_in 'circle_name', with: '先にあるサークル'
    within('dialog#admin-edit-dialog') { click_on '保存' }

    within('dialog#admin-edit-dialog[open]') do
      assert_selector '[data-admin-form-error-summary]', text: /すでに存在します|has already been taken/
      # エラーがあるときのフォーカスは、入力欄ではなくエラー要約
      assert_selector '[data-admin-form-error-summary]:focus'
      assert_field 'circle_name', with: '先にあるサークル'
    end
    assert_equal '改名したいサークル', circle.reload.name
  end

  # Rails はフォームを描くたびに authenticity_token を別の値で包む。比べる値に入っていると、描き直したあとは何も変えていなくても「変えた」になる
  test 'closing after a refused save without changing anything does not ask for confirmation' do
    Circle.create!(name: '先にあるサークル')
    circle = Circle.create!(name: '改名したいサークル')

    visit admin_circle_path(circle)
    click_on '名前を編集'
    fill_in 'circle_name', with: '先にあるサークル'
    within('dialog#admin-edit-dialog') { click_on '保存' }
    # Turbo は描き直してから少し待って、エラー要約にフォーカスを移す。移る前に打ち始めると、途中の文字がエラー要約に取られる
    assert_selector 'dialog#admin-edit-dialog[open] [data-admin-form-error-summary]:focus'

    # 名前を開いたときの値に戻せば、描き直したフォームも開いたときと同じ値になる
    fill_in 'circle_name', with: '改名したいサークル'
    within('dialog#admin-edit-dialog') { click_on 'キャンセル' }

    assert_no_selector 'dialog#admin-edit-dialog[open]'
    assert_no_selector 'dialog#admin-confirm[open]'
  end

  # 外部リンクの欄は詳細ページの下のほうにある。保存で読み直しても、見ていた場所から動かさない
  test 'saving keeps the scroll position of the detail page' do
    page.driver.browser.manage.window.resize_to(1000, 420)
    song = create_song(title: 'スクロールの曲')

    visit admin_song_path(song)
    page.execute_script('window.scrollTo(0, document.documentElement.scrollHeight)')
    assert_operator page.evaluate_script('window.scrollY'), :>, 50
    before = page.evaluate_script('window.scrollY')

    click_on '外部リンクを編集'
    fill_in 'song_youtube_url', with: YOUTUBE_URL
    within('dialog#admin-edit-dialog') { click_on '保存' }

    assert_selector '[data-admin-detail-services="1"] a', text: YOUTUBE_URL
    assert_no_selector 'dialog#admin-edit-dialog[open]'
    # 追加された外部リンクの行の分だけ、下端が伸びる。上へ戻っていないことを確かめる
    assert_operator page.evaluate_script('window.scrollY'), :>=, before - 50

    # 通知は、スクロールした先（ページの下のほう）でも画面の中に出る（ページの先頭の通知は、ここからは見えなかった）
    assert_selector "#{TOAST_REGION}:popover-open [data-admin-toast='notice']", text: /を更新しました。/
    top, bottom, height = page.evaluate_script(<<~JS)
      (() => { const box = document.querySelector("[data-admin-toast]").getBoundingClientRect(); return [box.top, box.bottom, window.innerHeight] })()
    JS
    assert_operator top, :>=, 0
    assert_operator bottom, :<=, height
  end
end
