require 'test_helper'

module Admin
  # 編集ボタンと追加ボタンから開くダイアログ。枠（Turbo-Frame）つきの要求のときだけ、外枠なしのフォームを返す
  class EditDialogTest < ActionDispatch::IntegrationTest
    include ResourcePathHelper

    DIALOG_FRAME = 'admin-edit-dialog-frame'.freeze
    DIALOG = { 'Turbo-Frame' => DIALOG_FRAME }.freeze

    # --- 編集（枠つき） ---

    test 'a dialog edit request renders only the frame with the form, focusing the first field' do
      song = create_song

      get edit_admin_song_path(song), headers: DIALOG

      assert_response :success
      # 枠の中身だけを返す（外枠を描くと、ダイアログの中に画面ごと入ってしまう）
      assert_select '#admin-main', 0
      assert_select '.app-sidebar, .app-header', 0
      assert_select "turbo-frame##{DIALOG_FRAME}" do
        # 見出しは押したボタンと同じ文言。どの曲かは見出しの上に出し、ダイアログの説明（aria-describedby）にする
        assert_select 'h1#admin-edit-dialog-title', text: '外部リンクを編集'
        assert_select 'p#admin-edit-dialog-record', text: /#{Regexp.escape(song.title)}/
        assert_select 'form[action=?]', admin_song_path(song)
      end
      # 開いたときのフォーカスは autofocus で決める（最初の入力欄だけ）
      assert_select '[autofocus]', 1
      assert_select 'input[autofocus][name="song[youtube_url]"]'
      # キャンセルはダイアログを閉じるボタンで、ページを移るリンクではない
      assert_select 'button[type="button"][data-action="edit-dialog#close"]', text: 'キャンセル'
      # 保存を送っている間は、キャンセルを押せなくする（コントローラーが closer として探す）
      assert_select 'button[data-action="edit-dialog#close"][data-edit-dialog-target="closer"]', text: 'キャンセル'
      assert_select 'a', text: 'キャンセル', count: 0
      assert_select '.edit-dialog-actions button[type="submit"][data-turbo-submits-with]'
    end

    test 'an edit request without the frame header stays the plain page' do
      song = create_song

      get edit_admin_song_path(song)

      assert_response :success
      assert_select '#admin-main'
      assert_select 'script[src*="/admin_next"]'
      assert_select "turbo-frame##{DIALOG_FRAME} h1#admin-edit-dialog-title", 0
      # 確認ダイアログ（レイアウト）の autofocus と区別するため、本文（#admin-main）の中だけを見る
      assert_select '#admin-main [autofocus]', 0
      assert_select 'a[href=?]', admin_song_path(song), text: 'キャンセル'
      assert_select '#admin-main button[data-action="edit-dialog#close"]', 0
      assert_select '.edit-dialog-actions', 0
    end

    # 別の枠の要求（一覧の枠など）では、ダイアログの中身を返さない
    test 'an edit request for another frame is not a dialog request' do
      song = create_song

      get edit_admin_song_path(song), headers: { 'Turbo-Frame' => 'admin-results' }

      assert_select "turbo-frame##{DIALOG_FRAME} h1#admin-edit-dialog-title", 0
      assert_select '#admin-main [autofocus]', 0
    end

    # JS が枠の応答を見て、ページとして開き直す前提の振る舞い（記録が消えていても、枠の中にホームが入らない）
    test 'a dialog edit request for a missing record redirects home' do
      get edit_admin_song_path(id: SecureRandom.uuid), headers: DIALOG

      assert_redirected_to admin_root_path
    end

    # --- 追加（枠つき） ---

    test 'every add button opens the dialog, and the dialog holds the form' do
      %i[circle karaoke_delivery_model dam_artist_url].each do |key|
        resource = ResourceRegistry.fetch(key)
        with_request_scoped_prosopite_scan { get admin_resources_path(resource) }
        assert_select "a[data-admin-new-link][data-turbo-frame='#{DIALOG_FRAME}'][href='#{new_admin_resource_path(resource)}']", 1, key

        get new_admin_resource_path(resource), headers: DIALOG
        assert_select '#admin-main', 0
        assert_select "turbo-frame##{DIALOG_FRAME} h1#admin-edit-dialog-title", text: "#{resource.label}を追加"
        assert_select '[autofocus]', 1, key
      end
    end

    test 'a dialog create refreshes the page and tells what was added' do
      assert_difference [-> { Circle.count }, -> { Admin::ChangeLog.where(event: 'create').count }], 1 do
        post admin_circles_path, params: { circle: { name: 'ダイアログで足すサークル' } }, headers: DIALOG
      end

      assert_equal 'text/vnd.turbo-stream.html', response.media_type
      assert_select 'turbo-stream[action="refresh"][method="morph"][scroll="preserve"]', 1
      assert_select '[data-admin-toast] [data-toasts-message]', text: /サークルを追加しました。\s*ダイアログで足すサークル/
    end

    test 'a refused dialog create stays in the dialog' do
      Circle.create!(name: '先にあるサークル')

      assert_no_difference -> { Circle.count } do
        post admin_circles_path, params: { circle: { name: '先にあるサークル' } }, headers: DIALOG
      end

      assert_response :unprocessable_content
      assert_select '#admin-main', 0
      assert_select "turbo-frame##{DIALOG_FRAME} h1#admin-edit-dialog-title", text: 'サークルを追加'
      assert_select '[data-admin-form-error-summary][autofocus]'
    end

    # --- 保存（枠つき） ---

    test 'a dialog update refreshes the page with a morph stream and shows the notice as a toast' do
      song = create_song

      assert_difference -> { Admin::ChangeLog.count }, 1 do
        patch admin_song_path(song), params: { song: { youtube_url: 'https://youtube.example/dialog' } }, headers: DIALOG
      end

      assert_response :success
      assert_equal 'text/vnd.turbo-stream.html', response.media_type
      # request-id を付けると、Turbo は自分が送った要求への refresh として無視する
      assert_select 'turbo-stream[action="refresh"][method="morph"][scroll="preserve"]', 1
      assert_select 'turbo-stream[request-id]', 0
      # 通知はこの応答でトーストの置き場に足す（ページの先頭の通知は、スクロールした先からは見えない）
      assert_select "turbo-stream[action='append'][target='admin-toast-region'] template [data-admin-toast='notice']", 1 do
        assert_select '[data-toasts-message]', text: /を更新しました。/
        assert_select 'button[aria-label="通知を閉じる"][data-action="toasts#dismiss"]'
      end
      assert_equal 'https://youtube.example/dialog', song.reload.youtube_url
      assert_equal 'update', Admin::ChangeLog.last.event
    end

    # flash に入れると、読み直しが行われなかったとき（その間にほかのページへ移ったときなど）に、次に開いた関係ないページに出る
    test 'a dialog update does not leave the notice in the flash for the next page' do
      song = create_song

      patch admin_song_path(song), params: { song: { youtube_url: 'https://youtube.example/no-flash' } }, headers: DIALOG
      get admin_songs_path

      assert_select '[data-admin-flash]', 0
      assert_select "##{UiHelper::TOAST_REGION} [data-admin-toast]", 0
    end

    # 置き場は最初からどのページにもあり、ダイアログの外に置く（モーダルの中の通知は、閉じると探せない）
    test 'every page holds an empty named toast region outside the dialog' do
      get admin_song_path(create_song)

      assert_select "#admin-toast-root[data-controller='toasts'] section##{UiHelper::TOAST_REGION}[popover='manual'][aria-label='通知']", 1
      assert_select "dialog #admin-toast-root, dialog ##{UiHelper::TOAST_REGION}", 0
      assert_select "##{UiHelper::TOAST_REGION} *", 0
      # ariaNotify がないブラウザのための live region も、最初からページに置く（あとから足した live region は読まれない）
      assert_select '#admin-toast-root [aria-live="polite"][data-toasts-target="announcer"]', 1
    end

    test 'a dialog update never carries the request id of the browser' do
      song = create_song

      patch admin_song_path(song), params: { song: { youtube_url: 'https://youtube.example/rid' } },
                                   headers: DIALOG.merge('X-Turbo-Request-Id' => 'abc-123')

      assert_select 'turbo-stream[action="refresh"][method="morph"]', 1
      assert_select 'turbo-stream[request-id]', 0
      assert_no_match(/abc-123/, response.body)
    end

    test 'a failed dialog update renders the frame again with the error summary focused' do
      model = create_delivery_model(name: '保存前の機種')

      assert_no_difference -> { Admin::ChangeLog.count } do
        patch admin_karaoke_delivery_model_path(model), params: { karaoke_delivery_model: { name: '' } }, headers: DIALOG
      end

      assert_response :unprocessable_content
      assert_select '#admin-main', 0
      assert_select "turbo-frame##{DIALOG_FRAME} h1#admin-edit-dialog-title"
      # エラーがあるときは、入力欄ではなくエラー要約にフォーカスを当てる
      assert_select '[autofocus]', 1
      assert_select '[data-admin-form-error-summary][autofocus]', text: /機種名/
      assert_select 'input[autofocus]', 0
      assert_select 'input[name="karaoke_delivery_model[name]"][aria-invalid="true"]'
      assert_equal '保存前の機種', model.reload.name
    end

    # 空の名前で保存に失敗すると、@record には入れかけの値が残る。見出し（ダイアログの名前）は保存前の名前にする
    test 'a failed dialog update keeps the heading with the name before the change' do
      model = create_delivery_model(name: '見出しの機種')

      patch admin_karaoke_delivery_model_path(model), params: { karaoke_delivery_model: { name: '' } }, headers: DIALOG

      assert_response :unprocessable_content
      assert_select 'h1#admin-edit-dialog-title', text: '見出しの機種を編集'
    end

    # 文言を決めたリソース（サークルは「名前を編集」）では、見出しは文言のまま。保存前の名前は見出しの上に出す
    test 'a failed dialog update of a labeled resource keeps the record name before the change above the heading' do
      circle = Circle.create!(name: '保存前のサークル')

      patch admin_circle_path(circle), params: { circle: { name: '' } }, headers: DIALOG

      assert_response :unprocessable_content
      assert_select 'h1#admin-edit-dialog-title', text: '名前を編集'
      assert_select 'p#admin-edit-dialog-record', text: '保存前のサークル'
    end

    test 'a plain edit page uses the same heading and breadcrumb as the edit button' do
      song = create_song

      get edit_admin_song_path(song)

      assert_select 'h1#admin-form-heading', text: '外部リンクを編集'
      assert_select 'p#admin-form-record', text: /#{Regexp.escape(song.title)}/
      assert_select '.breadcrumbs li[aria-current="page"]', text: '外部リンクを編集'
    end

    test 'a failed plain update keeps the heading and the breadcrumb with the name before the change' do
      model = create_delivery_model(name: '見出しの機種')

      patch admin_karaoke_delivery_model_path(model), params: { karaoke_delivery_model: { name: '' } }

      assert_response :unprocessable_content
      assert_select 'h1#admin-form-heading', text: '見出しの機種を編集'
      assert_select '.breadcrumbs li a', text: '見出しの機種'
      assert_select '.breadcrumbs li[aria-current="page"]', text: '編集'
    end

    test 'a failed dialog update for a duplicate circle name is refused in the frame' do
      Circle.create!(name: '重複するサークル')
      circle = Circle.create!(name: '重複させるサークル')

      patch admin_circle_path(circle), params: { circle: { name: '重複するサークル' } }, headers: DIALOG

      assert_response :unprocessable_content
      assert_select '#admin-main', 0
      assert_select '[data-admin-form-error-summary][autofocus]', text: /すでに存在します|has already been taken/
      assert_equal '重複させるサークル', circle.reload.name
    end

    test 'an update without the frame header still redirects and a failure renders the edit page' do
      model = create_delivery_model(name: '従来の機種')

      patch admin_karaoke_delivery_model_path(model), params: { karaoke_delivery_model: { name: '従来の改名' } }
      assert_redirected_to admin_karaoke_delivery_model_path(model)

      patch admin_karaoke_delivery_model_path(model), params: { karaoke_delivery_model: { name: '' } }
      assert_response :unprocessable_content
      assert_select '#admin-main'
      assert_select '#admin-main [autofocus]', 0
    end

    # --- 入力欄・閉じるボタン ---

    # URL の欄は、スマホで URL 用のキーボードを出し、勝手な大文字化・自動修正を止める。type は text のまま（ブラウザの検証で送信を止めない）
    test 'url inputs carry url keyboard hints while staying text inputs' do
      song = create_song

      get edit_admin_song_path(song), headers: DIALOG

      assert_select 'input[name="song[youtube_url]"][type="text"][inputmode="url"][autocapitalize="none"][autocorrect="off"][spellcheck="false"]'
    end

    test 'non url inputs do not get the url keyboard hint' do
      circle = Circle.create!(name: 'ヒントのないサークル')

      get edit_admin_circle_path(circle), headers: DIALOG

      assert_select 'input[name="circle[name]"]'
      assert_select 'input[name="circle[name]"][inputmode]', 0
    end

    # × はレイアウト側（admin/ui/_edit_dialog）にあるので、詳細ページで確かめる
    test 'the close button of the dialog is a closer target' do
      get admin_song_path(create_song)

      assert_select 'dialog#admin-edit-dialog button.edit-dialog-close[data-action="edit-dialog#close"][data-edit-dialog-target="closer"]', 1
      # 見出しが「外部リンクを編集」のとき、どの曲かは説明（見出しの上の記録の名前）で伝える
      assert_select 'dialog#admin-edit-dialog[aria-labelledby="admin-edit-dialog-title"][aria-describedby="admin-edit-dialog-record"]', 1
    end

    # --- 詳細ページの編集ボタン ---

    test 'every detail page opens its edit button in the dialog while keeping the edit page as href' do
      detail_records.each do |resource, record, label|
        with_request_scoped_prosopite_scan { get admin_resource_path(resource, record) }

        assert_response :success, "#{resource.key} show should render"
        assert_select 'dialog#admin-edit-dialog', 1, "#{resource.key} should hold the dialog"
        assert_select 'dialog#admin-edit-dialog turbo-frame#admin-edit-dialog-frame', 1
        assert_select "a[data-admin-edit-link][data-turbo-frame='#{DIALOG_FRAME}'][href=?]", edit_admin_resource_path(resource, record),
                      { count: 1, text: /#{Regexp.escape(label)}/ }, "#{resource.key} edit button"
      end
    end

    # ボタンと見出しは同じ定義（edit_label）から出す。文言を決めていない機種は、ボタンが「編集」で見出しが「〈名前〉を編集」
    test 'every dialog heading matches the edit button that opened it' do
      detail_records.each do |resource, record, label|
        get edit_admin_resource_path(resource, record), headers: DIALOG

        heading = resource.edit_label ? label : "#{record.name}を編集"
        assert_select 'h1#admin-edit-dialog-title', { text: heading }, "#{resource.key} heading"
        assert_select 'p#admin-edit-dialog-record', (resource.edit_label ? 1 : 0), "#{resource.key} record name"
      end
    end

    private

    # 詳細ページの編集ボタンが 6 種類ある記録
    def detail_records
      artist = create_display_artist
      circle = Circle.create!(name: '編集ボタンのサークル')
      circle.display_artists << artist
      post = JoysoundMusicPost.create!(title: '編集ボタンのポスト', artist: 'A', producer: 'P', url: 'https://example.com/music-post/dialog',
                                       delivery_deadline_on: Admin::DeliveryDeadlineWindows.current_date)
      [
        [ResourceRegistry.fetch(:song), create_song(display_artist: artist), '外部リンクを編集'],
        [ResourceRegistry.fetch(:display_artist), artist, '読み・URL を編集'],
        [ResourceRegistry.fetch(:circle), circle, '名前を編集'],
        [ResourceRegistry.fetch(:karaoke_delivery_model), create_delivery_model, '編集'],
        [ResourceRegistry.fetch(:joysound_music_post), post, 'JOYSOUND URL を編集'],
        [ResourceRegistry.fetch(:dam_artist_url), DamArtistUrl.create!(url: 'https://example.com/dam/dialog'), 'URL を編集']
      ]
    end

    def with_request_scoped_prosopite_scan
      Prosopite.finish
      Prosopite.scan
      yield
    ensure
      Prosopite.finish
    end
  end
end
