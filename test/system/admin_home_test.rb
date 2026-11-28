require 'application_system_test_case'

class AdminHomeTest < ApplicationSystemTestCase
  setup do
    @song = create_song(title: 'ホームから探すテスト曲')
  end

  test 'slash focuses the header search and Enter opens the songs list' do
    visit admin_root_path
    assert_selector '[data-admin-next-action]'

    page.send_keys('/')
    assert_equal 'q', page.evaluate_script('document.activeElement.name')

    page.send_keys('ホームから探す', :enter)

    assert_current_path(%r{/admin/songs\?q=})
    assert_text @song.title
  end

  test 'a collapsed menu group opens and closes' do
    visit admin_root_path

    assert_no_selector '[data-admin-nav-item="dam_songs"]'
    click_on '取得データ'
    assert_selector '[data-admin-nav-item="dam_songs"]'
    assert_selector 'button[aria-expanded="true"]', text: '取得データ'

    click_on '取得データ'
    assert_no_selector '[data-admin-nav-item="dam_songs"]'
  end
end
