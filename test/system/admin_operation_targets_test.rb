require 'application_system_test_case'

class AdminOperationTargetsTest < ApplicationSystemTestCase
  setup do
    @artists = %w[いずみん めらみぽっぷ ランコ].map { |singer| create_display_artist(name: "紐づけ検証のサークル feat.#{singer}") }
    @circle = Circle.create!(name: '紐づけ検証のサークル')
  end

  test 'unchecked rows are left out, and the button tells how many will be linked' do
    visit operation_admin_display_artists_path(operation: 'link_leading_name_circles')
    assert_button '実行する（3件）'

    # 名前を押しても、行のほかの場所を押しても外れる
    find('label', text: '紐づけ検証のサークル feat.めらみぽっぷ').click
    assert_button '実行する（2件）'
    assert page.evaluate_script("document.querySelector('[data-checklist-target=all]').indeterminate")

    # 一部だけのときに見出しを押すと全部に戻り、もう一度押すと全部外れる
    find('[aria-label="すべて選ぶ"]').click
    assert_button '実行する（3件）'
    find('[aria-label="すべて選ぶ"]').click
    assert_button '実行する（0件）', disabled: true

    find('label', text: '紐づけ検証のサークル feat.ランコ').click
    click_button '実行する（1件）'

    assert_text '1件のアーティストにサークルを紐づけました。'
    assert_current_path admin_display_artists_path
    assert_equal [@artists.last], @circle.display_artists.to_a
  end

  test 'enter on a checkbox does not run the operation' do
    visit operation_admin_display_artists_path(operation: 'link_leading_name_circles')
    find_field('紐づけ検証のサークル feat.ランコ').send_keys(:enter)
    find_field('紐づけ検証のサークル feat.ランコ').send_keys(:space)

    assert_button '実行する（2件）'
    assert_empty @circle.display_artists
  end

  # 実行のボタンは画面の下に留まる。Tab で移ったチェックを、その下に隠さない
  test 'the checkbox focused with the tab key is not hidden behind the run button' do
    Prosopite.pause { 30.times { |i| create_display_artist(name: format('紐づけ検証のサークル feat.歌手%02d', i)) } }
    visit operation_admin_display_artists_path(operation: 'link_leading_name_circles')
    find('[aria-label="すべて選ぶ"]').send_keys(:tab)

    hidden = Array.new(32) do
      page.driver.browser.action.send_keys(:tab).perform
      page.evaluate_script("document.activeElement.type === 'checkbox' && document.activeElement.getBoundingClientRect().bottom > document.querySelector('.checklist-actions').getBoundingClientRect().top")
    end
    assert_equal 0, hidden.count(true)
  end
end
