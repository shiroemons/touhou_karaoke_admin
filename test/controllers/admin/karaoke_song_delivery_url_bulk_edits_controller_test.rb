require 'test_helper'

module Admin
  class KaraokeSongDeliveryUrlBulkEditsControllerTest < ActionDispatch::IntegrationTest
    test 'shows all song rows with delivery url columns' do
      linked_song = create_song(title: 'Delivery URL Linked Song')
      linked_song.original_songs << create_original_song(title: 'Delivery URL Linked Original')
      missing_song = create_song(title: 'Delivery URL Missing Song')

      get admin_karaoke_song_delivery_url_bulk_edit_path

      assert_response :success
      assert_select 'h1', text: '配信URL編集'
      assert_select 'div.overflow-x-auto[tabindex="0"][role="region"][aria-label="配信URL編集の表"]'
      assert_select 'table[data-admin-bulk-edit-table] caption.sr-only', text: '配信URL編集の表'
      KaraokeSongDeliveryUrlBulkEditor::COLUMNS.each do |column|
        assert_select 'th[scope="col"][title=?]', column, text: KaraokeSongTsvColumns.label(column)
      end
      assert_equal KaraokeSongDeliveryUrlBulkEditor::COLUMNS, css_select('thead th').pluck('title')
      assert_select 'textarea[name="bulk_tsv"]' do |elements|
        assert_equal KaraokeSongTsvColumns.labels(KaraokeSongDeliveryUrlBulkEditor::COLUMNS).join("\t"), elements.first['placeholder']
        assert_equal '配信URL TSV', elements.first['aria-label']
        assert_equal 'admin-delivery-url-bulk-tsv-help', elements.first['aria-describedby']
      end
      # TSV の反映は TSV の楽曲 ID の行が対象で、表の入力は使わない（「表示中の入力欄へ反映」と書いていたが、そうは動かない）
      assert_select '#admin-delivery-url-bulk-tsv-help', text: /表に出ていない楽曲も.*TSVがあるときは、チェックも反映もTSVの内容で行い、表の入力は使いません/
      assert_select "input[name=?]", "songs[#{linked_song.id}][youtube_url]"
      assert_select "input[name=?]", "songs[#{linked_song.id}][line_music_url]"
      assert_select "input[name=?][placeholder=?]", "songs[#{linked_song.id}][youtube_url]", 'https://www.youtube.com/watch?v=...'
      assert_select "input[name=?][placeholder=?]", "songs[#{linked_song.id}][line_music_url]", 'https://music.line.me/webapp/track/...'
      assert_select "input[name=?][aria-label=?]", "songs[#{linked_song.id}][youtube_url]", "#{linked_song.title}のYouTube URL"
      assert_select "input[name=?][aria-label=?]", "songs[#{linked_song.id}][line_music_url]", "#{linked_song.title}のLINE MUSIC URL"
      assert_select 'button.btn.btn-ghost.btn-xs[data-admin-copy-text=?][aria-label=?]', linked_song.display_artist.name, "#{linked_song.display_artist.name}をコピー"
      assert_select 'a[data-admin-copy-text]', count: 0
      assert_select 'a[href=?]', admin_song_path(linked_song), text: linked_song.title
      assert_select 'form[role="search"][method="get"] label.input input[type="search"][name="q"][aria-label]'
      assert_select 'form[role="search"] button[type="submit"]', text: '絞り込む'
      assert_select '.alert-warning', text: /反映は配信URLを更新するため、先に変更チェックで内容を確認してください。/
      assert_select '#admin-delivery-url-bulk-update-note', text: '反映は配信URLを更新するため、先に変更チェックで内容を確認してください。'
      assert_select 'button[aria-label="配信URL変更チェックを実行"][name="mode"][value="preview"]'
      # 読み上げの名前は見えている文字のまま（別の aria-label にしない）。何をするかは注意書きで伝える
      assert_select 'button:not([aria-label])[aria-describedby="admin-delivery-url-bulk-update-note"][name="mode"][value="update"][disabled]', text: 'チェック結果を反映'
      assert_select 'fieldset legend', text: '設定済みを非表示'
      assert_select 'fieldset input.checkbox.checkbox-sm[name="missing_url_columns[]"][value="youtube_url"]'
      missing_url_column_ids = css_select('input[name="missing_url_columns[]"]').filter_map { |element| element['id'] }
      assert_equal missing_url_column_ids.uniq, missing_url_column_ids
      # 種別は一覧と同じ見た目の切り替えボタン（絞り込みフォームの送信ボタン）。選ばれているものは aria-pressed で伝える
      assert_select 'form[role="search"] [role="group"][aria-labelledby="admin-delivery-url-kind-label"] button.join-item[type="submit"][name="karaoke_type"]', minimum: 2
      assert_select 'button[data-admin-kind-segment=""][aria-pressed="true"]', text: '全種別'
      assert_select 'button[data-admin-kind-segment="DAM"][aria-pressed="false"]', text: 'DAM'
      assert_select 'select[name="karaoke_type"]', count: 0
      assert_select 'select[name="sort"][aria-label="並び替え項目"] option[selected][value="created_at"]'
      assert_select 'select[name="direction"][aria-label="並び順"] option[selected][value="desc"]'
      assert_select 'select[name="per_page"]', count: 0
      assert_select '[data-admin-auto-submit]', count: 0
      # 横に流れる表の包み: パネル（グリッドの中で縮める min-w-0）の直下に影の包み、その中身は表だけ
      assert_select '.panel.min-w-0 > .scroll-shadow.overflow-x-auto[role="region"][tabindex="0"] > table[data-admin-bulk-edit-table]:only-child'
      assert_includes response.body, linked_song.title
      assert_includes response.body, missing_song.title
      assert_includes response.body, 'Delivery URL Linked Original'
      assert_select 'a[href=?]', admin_karaoke_song_bulk_edit_path(status: 'all'), text: /原曲紐付け/
      assert_select 'a[href=?]', admin_songs_path, text: /配信曲一覧/
    end

    test 'renders in the new admin shell with a mobile notice and the breadcrumb' do
      create_song(title: 'Delivery URL Shell Song')

      get admin_karaoke_song_delivery_url_bulk_edit_path

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'script[src*="/application"]', count: 0
      assert_select '[data-admin-delivery-url-editing-mobile].md\:hidden', text: /配信URL編集は PC で開いてください。/
      assert_select '[data-admin-delivery-url-editing-mobile] a[href=?]', admin_songs_path
      assert_select 'nav[aria-label="現在地"] li a[href=?]', admin_songs_path, text: '配信曲'
      assert_select 'nav[aria-label="現在地"] li[aria-current="page"]', text: '配信URL編集'
      assert_select '[data-admin-list-count="1"]'
      assert_select 'form[data-turbo="false"][data-controller~="bulk-edit"][data-action~="submit->confirm-submit#submit"] button.btn-primary[name="mode"][value="preview"]'
    end

    test 'the apply button asks for confirmation through turbo-confirm' do
      song = create_song(title: 'Delivery URL Confirm Song', youtube_url: '')

      post admin_karaoke_song_delivery_url_bulk_edit_path, params: { mode: 'preview', songs: { song.id => { youtube_url: 'https://youtube.example/confirm' } } }

      assert_response :success
      assert_confirmation_prompt 'button.btn-warning[name="mode"][value="update"]', '配信URLの変更をDBに反映します。変更チェック結果を確認済みですか？'
      assert_select 'button.btn-warning[name="mode"][value="update"][disabled]', false
    end

    test 'searches the same fields as the song list and not the url' do
      artist = create_display_artist(name: 'Delivery Search Artist', name_reading: 'でりばりーあーてぃすと')
      title_song = create_song(display_artist: artist, title: 'Delivery Search Title', title_reading: 'でりばりーよみ', song_number: '9876-54', url: 'https://example.com/delivery-url-only-needle')
      other_song = create_song(display_artist: create_display_artist(name: 'Delivery Other Artist'), title: 'Delivery Other Song')
      original_song_match = create_song(display_artist: artist, title: 'Delivery Original Match Song')
      original_song_match.original_songs << create_original_song(title: 'Delivery Original Needle')

      {
        'Search Title' => title_song,
        'でりばりーよみ' => title_song,
        'デリバリーヨミ' => title_song,
        '9876-54' => title_song,
        'でりばりーあーてぃすと' => title_song
      }.each do |term, expected|
        # 検索語ごとに別の画面の読み込みなので、同じ形の問い合わせの繰り返しを N+1 と見なさないよう区切る
        Prosopite.finish
        Prosopite.scan
        get admin_karaoke_song_delivery_url_bulk_edit_path, params: { q: term }

        assert_includes response.body, expected.title, term
        assert_not_includes response.body, other_song.title, term
      end

      get admin_karaoke_song_delivery_url_bulk_edit_path, params: { q: 'delivery-url-only-needle' }

      assert_select 'tbody tr', 0

      get admin_karaoke_song_delivery_url_bulk_edit_path, params: { q: 'Original Needle' }

      assert_includes response.body, original_song_match.title
      assert_not_includes response.body, title_song.title
      assert_select 'input[type="search"][name="q"][value="Original Needle"]'
    end

    test 'filters songs by missing delivery url columns' do
      missing_youtube_song = create_song(title: 'Missing YouTube URL Song', youtube_url: '', spotify_url: '')
      filled_youtube_song = create_song(title: 'Filled YouTube URL Song', youtube_url: 'https://youtube.example/watch', spotify_url: '')
      filled_spotify_song = create_song(title: 'Filled Spotify URL Song', youtube_url: '', spotify_url: 'https://open.spotify.example/track')

      get admin_karaoke_song_delivery_url_bulk_edit_path, params: { missing_url_columns: ['youtube_url'] }

      assert_response :success
      assert_includes response.body, missing_youtube_song.title
      assert_not_includes response.body, filled_youtube_song.title
      assert_includes response.body, filled_spotify_song.title
      assert_select 'input[name="missing_url_columns[]"][value="youtube_url"][checked]'

      get admin_karaoke_song_delivery_url_bulk_edit_path, params: { missing_url_columns: %w[youtube_url spotify_url] }

      assert_response :success
      assert_includes response.body, missing_youtube_song.title
      assert_not_includes response.body, filled_youtube_song.title
      assert_not_includes response.body, filled_spotify_song.title
      assert_select 'input[name="missing_url_columns[]"][value="youtube_url"][checked]'
      assert_select 'input[name="missing_url_columns[]"][value="spotify_url"][checked]'
      assert_select 'input[name="missing_url_columns[]"][checked]', count: 2
    end

    test 'an empty result lets the words and the filters be dropped separately' do
      create_song(title: 'URL 編集の 0 件', youtube_url: 'https://www.youtube.com/watch?v=empty')

      get admin_karaoke_song_delivery_url_bulk_edit_path, params: { q: '一致しないURL編集検索語', sort: 'title' }

      assert_response :success
      assert_select 'tbody tr', 0
      assert_select 'div[tabindex="0"][role="region"]'
      assert_select '[data-admin-empty][role="status"] p', text: '「一致しないURL編集検索語」に一致する楽曲がありません'
      # 0 件の案内は影の包みの外（パネルの直下）。包みは flex なので、中にあると表の横の画面外に押し出される
      assert_select '.scroll-shadow [data-admin-empty]', 0
      assert_select '.panel > [data-admin-empty]'
      assert_select '[data-admin-empty] a[data-admin-clear="query"][href=?]', admin_karaoke_song_delivery_url_bulk_edit_path(sort: 'title', direction: 'desc'), text: /検索語を外す/
      assert_select '[data-admin-empty] a[data-admin-clear="filters"]', 0

      # 絞り込みだけで 0 件（YouTube が設定済みの曲しかない）なら、検索語を残して絞り込みだけを外せる
      get admin_karaoke_song_delivery_url_bulk_edit_path, params: { q: 'URL 編集', missing_url_columns: ['youtube_url'] }

      assert_select 'tbody tr', 0
      assert_select '[data-admin-empty] a[data-admin-clear="filters"][href=?]',
                    admin_karaoke_song_delivery_url_bulk_edit_path(q: 'URL 編集', sort: 'created_at', direction: 'desc'), text: /絞り込みを外す/
      assert_select '[data-admin-empty] a[data-admin-clear="query"]'
    end

    test 'labels pagination navigation with fixed 50 rows per page' do
      artist = create_display_artist(name: 'Delivery Pagination Artist')
      101.times { |index| create_song(display_artist: artist, title: "Delivery Pagination Song #{index}") }

      get admin_karaoke_song_delivery_url_bulk_edit_path, params: { q: 'Delivery Pagination', sort: 'title', direction: 'asc', per_page: 25 }

      assert_response :success
      assert_select 'nav[aria-label="配信URL編集のページ移動"] span[aria-current="page"]', text: %r{1 / 3}
      assert_select 'tbody tr', 50
      assert_select 'p', text: %r{表示中\s+50\s+/ 101 件}
      assert_select 'nav[aria-label="配信URL編集のページ移動"] a[rel="next"][href=?]',
                    admin_karaoke_song_delivery_url_bulk_edit_path(q: 'Delivery Pagination', sort: 'title', direction: 'asc', page: 2), text: /次へ/
      assert_select 'nav[aria-label="配信URL編集のページ移動"] a[rel="prev"]', count: 0

      get admin_karaoke_song_delivery_url_bulk_edit_path, params: { q: 'Delivery Pagination', page: 3 }

      assert_select 'tbody tr', 1
      assert_select 'nav[aria-label="配信URL編集のページ移動"] a[rel="prev"]', text: /前へ/
      assert_select 'nav[aria-label="配信URL編集のページ移動"] a[rel="next"]', count: 0
    end

    # 反映で行が減ると、戻り先のページ番号が総ページ数を超える。大きすぎる番号は OFFSET があふれる。どちらも最後のページに丸める
    # （1 テストで何度も開くと、別々のリクエストの同じ問い合わせが N+1 と判定されるので、番号ごとに分ける）
    { 'just past the end' => 3, 'too large for OFFSET' => 10**20 }.each do |label, page|
      test "a page #{label} falls back to the last page" do
        artist = create_display_artist(name: 'Delivery Last Page Artist')
        51.times { |index| create_song(display_artist: artist, title: "Delivery Last Page Song #{index}") }

        get admin_karaoke_song_delivery_url_bulk_edit_path, params: { q: 'Delivery Last Page', page: }

        assert_response :success
        assert_select 'nav[aria-label="配信URL編集のページ移動"] span[aria-current="page"]', text: %r{2 / 2}
        assert_select 'tbody tr', 1
      end
    end

    test 'filters songs by karaoke type' do
      dam_artist = create_display_artist(karaoke_type: 'DAM', name: 'DAM Filter Artist')
      joysound_artist = create_display_artist(karaoke_type: 'JOYSOUND', name: 'JOYSOUND Filter Artist')
      dam_song = create_song(display_artist: dam_artist, title: 'DAM Karaoke Type Filter Song')
      joysound_song = create_song(display_artist: joysound_artist, title: 'JOYSOUND Karaoke Type Filter Song')

      get admin_karaoke_song_delivery_url_bulk_edit_path, params: { karaoke_type: 'DAM' }

      assert_response :success
      assert_includes response.body, dam_song.title
      assert_not_includes response.body, joysound_song.title
      assert_select 'button[data-admin-kind-segment="DAM"][aria-pressed="true"]', text: 'DAM'
      assert_select 'button[data-admin-kind-segment=""][aria-pressed="false"]'
      # 「絞り込む」で送っても種別が外れないよう、ボタンがいまの種別を送る（隠し項目は置かない。置くと種別のボタンと二重に送る）
      assert_select 'form[role="search"] button[type="submit"][name="karaoke_type"][value="DAM"]:not([data-admin-kind-segment])', text: '絞り込む'
      assert_select 'form[role="search"] input[name="karaoke_type"]', 0
      # 検索窓で Enter を押したときに送るのは、フォームで最初の送信ボタン。それが「絞り込む」でないと種別が変わってしまう
      assert_equal '絞り込む', css_select('form[role="search"] button[type="submit"]').first.text.strip
    end

    test 'the kind switch sends the other conditions of the same form' do
      create_song(title: 'Kind Switch Song', youtube_url: '')

      get admin_karaoke_song_delivery_url_bulk_edit_path, params: { q: 'Kind', sort: 'title', direction: 'asc', missing_url_columns: ['youtube_url'] }

      # 種別のボタンは検索語・並び替え・チェックと同じ GET のフォームにあるので、まだ送っていない変更も一緒に送る
      assert_select 'form[role="search"][method="get"]' do
        assert_select 'button[type="submit"][name="karaoke_type"][value="DAM"][data-admin-kind-segment="DAM"]'
        assert_select 'input[name="q"][value="Kind"]'
        assert_select 'select[name="sort"] option[selected][value="title"]'
        assert_select 'select[name="direction"] option[selected][value="asc"]'
        assert_select 'input[name="missing_url_columns[]"][value="youtube_url"][checked]'
      end
      assert_select 'a[data-admin-kind-segment]', 0
    end

    test 'sorts songs by selected delivery url sort order' do
      # 既定（追加日の新しい順）と YouTube の昇順で、並びが逆になるデータにする（同じ並びだと、並べ替えが壊れても落ちない）
      older_song = create_song(title: 'Older Registered Song', youtube_url: 'https://youtube.example/a', created_at: 2.days.ago)
      newer_song = create_song(title: 'Newer Registered Song', youtube_url: 'https://youtube.example/b', created_at: 1.day.ago)

      get admin_karaoke_song_delivery_url_bulk_edit_path

      assert_response :success
      assert_operator response.body.index(newer_song.title), :<, response.body.index(older_song.title)

      get admin_karaoke_song_delivery_url_bulk_edit_path, params: { sort: 'youtube_url', direction: 'asc' }

      assert_response :success
      assert_operator response.body.index(older_song.title), :<, response.body.index(newer_song.title)
      assert_select 'select[name="sort"] option[selected][value="youtube_url"]'
      assert_select 'select[name="direction"] option[selected][value="asc"]'
    end

    test 'updates visible form rows' do
      song = create_song(title: 'Controller Delivery URL Song')
      original_song = create_original_song(title: 'Controller Delivery URL Original')
      song.original_songs << original_song

      post admin_karaoke_song_delivery_url_bulk_edit_path(missing_url_columns: ['youtube_url']), params: {
        songs: {
          song.id => {
            youtube_url: 'https://youtube.example/controller',
            nicovideo_url: '',
            apple_music_url: '',
            youtube_music_url: '',
            spotify_url: 'https://open.spotify.example/controller',
            line_music_url: 'https://music.line.example/controller'
          }
        }
      }

      assert_redirected_to admin_karaoke_song_delivery_url_bulk_edit_path(missing_url_columns: ['youtube_url'])
      follow_redirect!
      assert_select '[data-admin-flash="notice"]', text: '更新が完了しました。更新件数: 1件、変更なし: 0件'
      assert_equal [original_song], song.reload.original_songs.to_a
      assert_equal 'https://youtube.example/controller', song.youtube_url
      assert_equal 'https://open.spotify.example/controller', song.spotify_url
      assert_equal 'https://music.line.example/controller', song.line_music_url
    end

    test 'previews delivery url changes without updating records' do
      artist = create_display_artist(karaoke_type: 'JOYSOUND(うたスキ)', name: 'Controller Delivery URL Preview Artist')
      song = create_song(display_artist: artist, title: 'Controller Delivery URL Preview Song', youtube_url: '')

      post admin_karaoke_song_delivery_url_bulk_edit_path, params: {
        mode: 'preview',
        songs: {
          song.id => {
            youtube_url: 'https://youtube.example/preview',
            nicovideo_url: '',
            apple_music_url: '',
            youtube_music_url: '',
            spotify_url: '',
            line_music_url: ''
          }
        }
      }

      assert_response :success
      assert_select 'section[data-admin-delivery-url-preview][aria-labelledby="admin-delivery-url-bulk-preview-heading"] h2#admin-delivery-url-bulk-preview-heading', text: '配信URL更新チェック結果'
      assert_select '[data-admin-delivery-url-preview-row]', text: /Controller Delivery URL Preview Song/
      # 種別は表のバッジと同じ呼び名
      assert_select '[data-admin-delivery-url-preview-row] span.text-muted', text: 'うたスキ / Controller Delivery URL Preview Artist'
      assert_select '[data-admin-delivery-url-preview-row] li span', text: /YouTube URL/
      assert_select '[data-admin-delivery-url-preview-row] strong', text: %r{https://youtube.example/preview}
      assert_select '#admin-delivery-url-bulk-update-note', text: '変更チェック結果を確認済みです。反映すると表示中の配信URLでDBを更新します。'
      assert_select 'button[name="mode"][value="update"][disabled]', false
      # チェック結果が反映待ちなので、移動の前に確かめる印を付ける
      assert_select 'form[data-controller~="bulk-edit"][data-admin-bulk-edit-pending]'
      assert_equal '', song.reload.youtube_url
    end

    test 'a check that fails asks before leaving and one with nothing to apply does not' do
      song = create_song(title: 'Delivery Pending Song')
      blank_urls = { youtube_url: '', nicovideo_url: '', apple_music_url: '', youtube_music_url: '', spotify_url: '', line_music_url: '' }

      # 見つからない楽曲でエラーになっても、表は送った値のまま描き直すので、移動の前に確かめる
      post admin_karaoke_song_delivery_url_bulk_edit_path,
           params: { mode: 'preview', songs: { 'missing-song-id' => blank_urls.merge(youtube_url: 'https://youtube.example/missing'), song.id => blank_urls } }

      assert_response :unprocessable_content
      assert_select 'form[data-controller~="bulk-edit"][data-admin-bulk-edit-pending]'

      post admin_karaoke_song_delivery_url_bulk_edit_path, params: { mode: 'preview', songs: { song.id => blank_urls } }

      assert_response :success
      assert_select '[data-admin-delivery-url-preview]', text: /変更対象の行はありません/
      assert_select 'form[data-controller~="bulk-edit"]:not([data-admin-bulk-edit-pending])'
      # 変える行がなければ、反映は押せない。注意書きもそう言う
      assert_select 'button[name="mode"][value="update"][disabled]'
      assert_select '#admin-delivery-url-bulk-update-note', text: /反映する変更はありません/
    end

    test 'preview shows submitted youtube url instead of existing db value' do
      song = create_song(title: 'Controller Delivery URL Preview Submitted Song', youtube_url: 'https://youtube.example/existing-db-value')

      post admin_karaoke_song_delivery_url_bulk_edit_path, params: {
        mode: 'preview',
        songs: {
          song.id => {
            youtube_url: 'https://youtube.example/preview-submitted',
            nicovideo_url: '',
            apple_music_url: '',
            youtube_music_url: '',
            spotify_url: '',
            line_music_url: ''
          }
        }
      }

      assert_response :success
      assert_select 'input[name=?][value=?]', "songs[#{song.id}][youtube_url]", 'https://youtube.example/preview-submitted'
      assert_equal 'https://youtube.example/existing-db-value', song.reload.youtube_url
    end

    test 'changing the tsv after the check checks it again instead of applying it' do
      song = create_song(title: 'Delivery Changed After Check Song', spotify_url: '')
      tsv_with = ->(url) { [KaraokeSongDeliveryUrlBulkEditor::COLUMNS.join("\t"), [song.id, song.karaoke_type, song.display_artist.name, song.title, '', '', '', '', '', url, ''].join("\t")].join("\n") }

      post admin_karaoke_song_delivery_url_bulk_edit_path, params: { mode: 'preview', bulk_tsv: tsv_with.call('https://open.spotify.example/checked') }
      checked_input = css_select('input[type="hidden"][name="checked_input"]').first['value']

      # チェックのあとで TSV を書き換えてから反映すると、反映せずにチェックし直す
      post admin_karaoke_song_delivery_url_bulk_edit_path, params: { mode: 'update', checked_input:, bulk_tsv: tsv_with.call('https://open.spotify.example/changed') }

      assert_response :conflict
      assert_equal '', song.reload.spotify_url
      assert_select '[data-admin-flash="alert"]', text: /チェックのあとで入力が変わったので、反映せずにチェックし直しました/
      assert_select 'details[data-admin-bulk-tsv][open] textarea[name="bulk_tsv"]', text: %r{https://open\.spotify\.example/changed}
    end

    test 'a tsv check keeps the tsv so that applying it updates the songs in the tsv' do
      song = create_song(title: 'Delivery TSV Check Apply Song', spotify_url: '')
      tsv = [KaraokeSongDeliveryUrlBulkEditor::COLUMNS.join("\t"),
             [song.id, song.karaoke_type, song.display_artist.name, song.title, '', '', '', '', '', 'https://open.spotify.example/tsv-check', ''].join("\t")].join("\n")

      post admin_karaoke_song_delivery_url_bulk_edit_path, params: { mode: 'preview', bulk_tsv: tsv }

      assert_response :success
      assert_equal '', song.reload.spotify_url
      # 反映で同じ TSV を送るよう、欄に残して開いておく（空に戻していたので、反映は表の値＝DB の値で 0 件になっていた）
      assert_select 'details[data-admin-bulk-tsv][open] textarea[name="bulk_tsv"]', text: %r{https://open\.spotify\.example/tsv-check}
      assert_select '#admin-delivery-url-bulk-update-note', text: /TSVの配信URLでDBを更新します/
      assert_select '[data-admin-delivery-url-preview] p', text: /\ATSVの1件の楽曲を確認しました/
      assert_select 'form[data-controller~="bulk-edit"][data-admin-bulk-edit-pending]'

      post admin_karaoke_song_delivery_url_bulk_edit_path, params: { mode: 'update', bulk_tsv: css_select('textarea[name="bulk_tsv"]').first.text,
                                                                     checked_input: css_select('input[name="checked_input"]').first['value'] }

      assert_redirected_to admin_karaoke_song_delivery_url_bulk_edit_path
      assert_equal 'https://open.spotify.example/tsv-check', song.reload.spotify_url
    end

    test 'updates from pasted delivery url tsv' do
      song = create_song(title: 'Controller Delivery URL TSV Song')
      tsv = [
        KaraokeSongDeliveryUrlBulkEditor::COLUMNS.join("\t"),
        [
          song.id,
          song.karaoke_type,
          song.display_artist.name,
          song.title,
          '',
          '',
          '',
          'https://music.apple.example/controller',
          '',
          'https://open.spotify.example/controller',
          'https://music.line.example/controller'
        ].join("\t")
      ].join("\n")

      post admin_karaoke_song_delivery_url_bulk_edit_path, params: { bulk_tsv: tsv }

      assert_redirected_to admin_karaoke_song_delivery_url_bulk_edit_path
      assert_equal 'https://music.apple.example/controller', song.reload.apple_music_url
      assert_equal 'https://open.spotify.example/controller', song.spotify_url
      assert_equal 'https://music.line.example/controller', song.line_music_url
    end

    test 'updates from pasted delivery url tsv with Japanese column labels' do
      song = create_song(title: 'Controller Delivery URL Japanese TSV Song')
      tsv = [
        KaraokeSongTsvColumns.labels(KaraokeSongDeliveryUrlBulkEditor::COLUMNS).join("\t"),
        [
          song.id,
          song.karaoke_type,
          song.display_artist.name,
          song.title,
          '',
          'https://youtube.example/japanese-header',
          '',
          '',
          '',
          '',
          ''
        ].join("\t")
      ].join("\n")

      post admin_karaoke_song_delivery_url_bulk_edit_path, params: { bulk_tsv: tsv }

      assert_redirected_to admin_karaoke_song_delivery_url_bulk_edit_path
      assert_equal 'https://youtube.example/japanese-header', song.reload.youtube_url
    end

    test 'redirects with errors when pasted tsv has unknown song id' do
      song = create_song(title: 'Controller Delivery URL Invalid TSV Song', youtube_url: '')
      tsv = [
        KaraokeSongDeliveryUrlBulkEditor::COLUMNS.join("\t"),
        [
          'missing-song-id',
          song.karaoke_type,
          song.display_artist.name,
          song.title,
          '',
          'https://youtube.example/not-applied',
          '',
          '',
          '',
          '',
          ''
        ].join("\t")
      ].join("\n")

      post admin_karaoke_song_delivery_url_bulk_edit_path, params: { bulk_tsv: tsv }

      assert_redirected_to admin_karaoke_song_delivery_url_bulk_edit_path
      follow_redirect!
      assert_select '[data-admin-flash="alert"]', /missing-song-id/
      assert_equal '', song.reload.youtube_url
    end

    test 'sending back the rendered form after a check applies it without checking again' do
      song = create_song(title: 'Delivery Round Trip Song', youtube_url: '')

      get admin_karaoke_song_delivery_url_bulk_edit_path, params: { q: 'Delivery Round Trip Song' }
      action, fields = rendered_bulk_edit_form
      post action, params: fields.merge("songs[#{song.id}][youtube_url]" => 'https://youtube.example/round-trip', 'mode' => 'preview')

      assert_response :success
      # 描き直した画面のフォームをそのまま送ると、チェックした入力の印が一致して反映する（409 にならない）
      action, fields = rendered_bulk_edit_form
      assert_predicate fields['checked_input'], :present?
      post action, params: fields.merge('mode' => 'update')

      assert_response :redirect
      assert_equal 'https://youtube.example/round-trip', song.reload.youtube_url
    end

    private

    # 一括編集のフォームを、ブラウザが送るのと同じ並びの名前と値にする（ボタンの mode は呼ぶ側で足す）
    def rendered_bulk_edit_form
      form = css_select('form[data-controller~="bulk-edit"]').first
      fields = form.css('input[name], textarea[name]').to_h do |input|
        [input['name'], input.name == 'textarea' ? input.text.delete_prefix("\n") : input['value'].to_s]
      end
      [form['action'], fields]
    end
  end
end
