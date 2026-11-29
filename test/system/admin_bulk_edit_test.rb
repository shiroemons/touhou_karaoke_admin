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
