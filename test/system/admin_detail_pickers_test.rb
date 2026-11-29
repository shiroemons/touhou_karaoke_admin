require 'application_system_test_case'

# 詳細で関連を付け直すピッカーを、実際のブラウザで通す（検索 → 候補を選ぶ → 保存 → 詳細に出る）
class AdminDetailPickersTest < ApplicationSystemTestCase
  test 'a song without originals gets one from the picker on its detail page' do
    original = create_original(title: '東方紅魔郷', short_title: '紅')
    create_original_song(original:, title: '赤より紅い夢')
    song = create_song(title: 'ピッカーの確認の曲')

    visit admin_song_path(song)
    within('[data-admin-detail-originals]') do
      fill_in '原曲を検索して追加（チップを押すと外します）', with: '赤より'
      find('[data-admin-original-song-select="赤より紅い夢"]').click
      assert_selector '[data-admin-original-song-item="赤より紅い夢"]'
      click_on '原曲を保存'
    end

    assert_selector '[data-admin-flash="notice"]', text: '原曲紐付けを更新しました。'
    assert_selector '[data-admin-detail-originals="1"] a', text: '赤より紅い夢'
    assert_equal ['赤より紅い夢'], song.reload.original_songs.map(&:title)
  end

  # 登録済みは検索して選び、ないサークルはその場で足す。新しいサークルは保存のときに作る
  test 'an artist gets an existing circle and a new one from the circle picker' do
    existing = Circle.create!(name: 'YEKproject')
    existing.display_artists << create_display_artist(name: '別のアーティスト')
    artist = create_display_artist(name: 'YEKProject feat. 誰か')

    visit admin_display_artist_path(artist)
    within('[data-admin-detail-circles]') do
      search = find_field('サークルを検索して追加（見つからなければ、新しく追加できます）')
      # 大文字小文字の違いでも当たり、同じ名前があるので「新規」は出ない
      search.fill_in(with: 'yek project')
      assert_selector '#admin-circle-options [role=option]', text: 'YEKproject'
      assert_selector '#admin-circle-options [role=option]', text: 'アーティスト 1'
      assert_no_selector '#admin-circle-options [role=option]', text: '新しいサークルとして追加'
      search.send_keys(:enter)
      assert_selector '[data-circle-picker-chip][data-name="YEKproject"]'

      # 新規は Enter だけでは足さない。↓ で選んでから Enter
      search.fill_in(with: 'その場のサークル')
      assert_selector '#admin-circle-options [role=option]', text: '「その場のサークル」を新しいサークルとして追加'
      search.send_keys(:enter)
      assert_no_selector '[data-circle-picker-chip][data-name="その場のサークル"]'
      search.send_keys(:down, :enter)
      assert_selector '[data-circle-picker-chip][data-name="その場のサークル"]', text: '新規'
      # チップの × で検索欄に戻っても、一覧は開かない（スマホで保存ボタンを隠さない）
      search.fill_in(with: '')
      find('[data-circle-picker-chip][data-name="YEKproject"] button').click
      assert_no_selector '[data-circle-picker-chip][data-name="YEKproject"]'
      assert_selector '#admin-circle-search:focus'
      assert_selector '#admin-circle-options', visible: :hidden
      search.send_keys('yekproject')
      assert_selector '#admin-circle-options [role=option]', text: 'YEKproject'
      search.send_keys(:enter)
      assert_selector '[data-circle-picker-chip][data-name="YEKproject"]'
      click_on 'サークルを保存（新しいサークル 1 件を作成）'
    end

    assert_selector '[data-admin-flash="notice"]', text: 'サークルを更新しました（新しく作ったサークル：その場のサークル）。'
    assert_equal %w[YEKproject その場のサークル], artist.reload.circles.map(&:name)
  end
end
