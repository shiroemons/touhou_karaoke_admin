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
      assert_text '2件のアーティストに付けます。'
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

  private

  # 行を押すと詳細へ移るので、チェックのセルだけが選択になることも確かめている
  def choose_row(artist)
    find("tr[data-admin-record='#{artist.id}'] .select-cell label").click
  end
end
