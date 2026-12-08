require 'application_system_test_case'

# 「追加」のダイアログを、実際のブラウザで通す（ページを移らずに足し、開いていたページがその場で新しくなる）
class AdminNewDialogTest < ApplicationSystemTestCase
  test 'a circle is added from the list without leaving it' do
    Circle.create!(name: 'ダイアログ検証の先にあるサークル')
    visit admin_circles_path(q: 'ダイアログ検証')
    click_on '追加'

    within('dialog#admin-edit-dialog[open]') do
      assert_selector 'h1#admin-edit-dialog-title', text: 'サークルを追加'
      assert_selector '#circle_name:focus'
      # 同じ名前は足せず、開いたまま理由を出す
      fill_in 'circle_name', with: 'ダイアログ検証の先にあるサークル'
      click_on '追加'
      assert_selector '[data-admin-form-error-summary]:focus'
      fill_in 'circle_name', with: 'ダイアログ検証で足すサークル'
      click_on '追加'
    end

    assert_no_selector 'dialog#admin-edit-dialog[open]'
    assert_selector '[data-admin-toast]', text: /サークルを追加しました。\s*ダイアログ検証で足すサークル/
    # 絞り込んだ一覧のまま、足したサークルが並ぶ
    assert_selector 'a.row-link', text: 'ダイアログ検証で足すサークル'
    assert_current_path admin_circles_path(q: 'ダイアログ検証')
  end

  test 'adding a circle on the linking page brings its artists in and keeps the unchecked rows' do
    Circle.create!(name: '紐づけ検証のサークル')
    %w[ランコ めらみぽっぷ].each { |singer| create_display_artist(name: "紐づけ検証のサークル feat.#{singer}") }
    newcomer = create_display_artist(name: 'ダイアログ検証のサークル feat.ランコ')
    visit operation_admin_display_artists_path(operation: 'link_leading_name_circles')
    find('label', text: '紐づけ検証のサークル feat.ランコ').click
    assert_button '実行する（1件）'

    click_on 'サークルを追加'
    within('dialog#admin-edit-dialog[open]') do
      fill_in 'circle_name', with: 'ダイアログ検証のサークル'
      click_on '追加'
    end

    assert_no_selector 'dialog#admin-edit-dialog[open]'
    assert_selector "tr[data-admin-target='#{newcomer.id}']"
    assert_button '実行する（2件）'
    assert_unchecked_field '紐づけ検証のサークル feat.ランコ'
    assert_checked_field 'ダイアログ検証のサークル feat.ランコ'
  end

  # ダイアログの読み込みと保存は、一覧の続きの自動読み込みを止めない
  test 'the continuous list keeps reading on after a circle is added' do
    Prosopite.pause { 60.times { |i| Circle.create!(name: format('続きのサークル %02d', i)) } }
    visit admin_circles_path(q: '続きのサークル')
    find('button[data-admin-paging="continuous"]').click
    assert_selector 'button[aria-pressed="true"][data-admin-paging="continuous"]'

    click_on '追加'
    within('dialog#admin-edit-dialog[open]') do
      fill_in 'circle_name', with: '続きのサークル 99'
      click_on '追加'
    end
    assert_no_selector 'dialog#admin-edit-dialog[open]'
    assert_selector '[data-admin-list-count="61"]'

    page.execute_script('window.scrollTo(0, document.documentElement.scrollHeight)')
    assert_selector 'tr[data-admin-record]', count: 61
  end
end
