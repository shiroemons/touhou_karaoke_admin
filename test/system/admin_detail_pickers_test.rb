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
end
