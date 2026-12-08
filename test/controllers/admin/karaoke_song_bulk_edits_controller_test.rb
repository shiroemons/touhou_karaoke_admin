require 'test_helper'

module Admin
  class KaraokeSongBulkEditsControllerTest < ActionDispatch::IntegrationTest
    test 'shows missing original song rows in export column order' do
      artist = create_display_artist(name: 'Bulk Table Artist')
      missing_song = create_song(display_artist: artist, title: 'Bulk Missing Song')
      linked_song = create_song(display_artist: artist, title: 'Bulk Linked Song')
      linked_song.original_songs << create_original_song(title: 'Already Linked Original')

      get admin_karaoke_song_bulk_edit_path

      assert_response :success
      assert_select 'h1', text: '原曲紐付け'
      assert_select 'div.overflow-x-auto[tabindex="0"][role="region"][aria-label="原曲紐付けの表"]'
      assert_select 'table[data-admin-bulk-edit-table] caption.sr-only', text: '原曲紐付けの表'
      assert_select 'a[aria-current="page"]', text: /原曲紐付け/
      KaraokeSongBulkEditor::COLUMNS.each do |column|
        assert_select 'th[scope="col"][title=?]', column, text: KaraokeSongTsvColumns.label(column)
      end
      assert_select 'textarea[name="bulk_tsv"]' do |elements|
        assert_equal KaraokeSongTsvColumns.labels(KaraokeSongBulkEditor::COLUMNS).join("\t"), elements.first['placeholder']
        assert_equal '原曲紐付けTSV', elements.first['aria-label']
        assert_equal 'admin-karaoke-song-bulk-tsv-help', elements.first['aria-describedby']
      end
      # TSV の反映は TSV の楽曲 ID の行が対象で、表の入力は使わない（「表示中の入力欄へ反映」と書いていたが、そうは動かない）
      assert_select '#admin-karaoke-song-bulk-tsv-help', text: /表に出ていない楽曲も.*TSVがあるときは、チェックも反映もTSVの内容で行い、表の入力は使いません/
      # 原曲欄の貼り付けの説明は表の上に置く（TSV の欄の説明には入れない）。ふつうの貼り付けは 1 曲へ足し、
      # Cmd/Ctrl+Shift+V は 1 行ずつ下の曲へ配る（貼り付けのイベントは Shift を持たないので、キーで見分ける）
      assert_select '#admin-karaoke-song-bulk-tsv-help', text: /原曲欄/, count: 0
      assert_select '#admin-karaoke-song-bulk-paste-help', text: /改行ごとの原曲をその1曲へ追加します。.*（Windowsは CtrlShiftV）で貼り付けると、1行ずつ下の曲へ分けて入れます/
      assert_select '#admin-karaoke-song-bulk-paste-help kbd', 6
      assert_select '[data-admin-bulk-paste-status][role="status"]'
      assert_select 'form[role="search"][method="get"] label.input input[type="search"][name="q"][aria-label]'
      assert_select 'select[name="per_page"]', count: 0
      assert_select '.alert-warning', text: /反映はDBを更新するため、先に紐付けチェックで内容を確認してください。/
      assert_select '#admin-karaoke-song-bulk-update-note', text: '反映はDBを更新するため、先に紐付けチェックで内容を確認してください。'
      assert_select 'button[aria-label="原曲紐付けチェックを実行"][name="mode"][value="preview"]'
      assert_confirmation_prompt 'button.btn-warning', '配信曲の紐付けとURLをDBに反映します。チェック結果を確認済みですか？'
      assert_select 'form[data-turbo="false"][data-controller~="bulk-edit"] button.btn-primary[name="mode"][value="preview"]'
      # 読み上げの名前は見えている文字のまま（別の aria-label にしない）。何をするかは注意書きで伝える
      assert_select 'button:not([aria-label])[aria-describedby="admin-karaoke-song-bulk-update-note"][name="mode"][value="update"][disabled]', text: 'チェック結果を反映'
      assert_select "input[name=?]", "songs[#{missing_song.id}][original_songs]"
      assert_select "input[name=?][placeholder=?]", "songs[#{missing_song.id}][youtube_url]", 'https://www.youtube.com/watch?v=...'
      assert_select "input[name=?][placeholder=?]", "songs[#{missing_song.id}][spotify_url]", 'https://open.spotify.com/track/...'
      assert_select "input[aria-label=?][placeholder=?]", "#{missing_song.title}の原曲を検索", '原曲を検索'
      assert_select "input[name=?][aria-label=?]", "songs[#{missing_song.id}][youtube_url]", "#{missing_song.title}のYouTube URL"
      assert_select "input[name=?][aria-label=?]", "songs[#{missing_song.id}][spotify_url]", "#{missing_song.title}のSpotify URL"
      assert_select 'button.btn.btn-ghost.btn-xs[data-admin-copy-text=?][aria-label=?]', missing_song.display_artist.name, "#{missing_song.display_artist.name}をコピー"
      assert_select 'a[data-admin-copy-text]', count: 0
      assert_select 'a[href=?]', admin_song_path(missing_song), text: missing_song.title
      assert_select '[data-admin-original-song-picker]'
      assert_select '[data-admin-original-song-search][role="combobox"][aria-haspopup="listbox"][aria-expanded="false"][aria-autocomplete="list"][aria-controls][aria-describedby]'
      assert_select '[data-admin-original-song-search][id]', count: 0
      assert_select '[data-admin-original-song-options][role="listbox"][aria-label][hidden]'
      assert_select '[data-admin-original-song-picker-status][role="status"][aria-live="polite"][aria-atomic="true"][id]'
      assert_includes response.body, missing_song.title
      assert_not_includes response.body, linked_song.title
    end

    test 'renders in the new admin shell with a mobile notice and a link to the song list' do
      get admin_karaoke_song_bulk_edit_path

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'script[src*="/application"]', count: 0
      assert_select '[data-admin-original-linking-mobile].md\:hidden', text: /原曲紐付けは PC で開いてください。スマホでは配信曲の詳細の「原曲」で、候補から選んで紐付けられます。/
      assert_select '[data-admin-original-linking-mobile] a[href=?]', admin_songs_path(filters: { original_link: 'missing' })
      assert_select 'a.btn[href=?]', admin_songs_path(filters: { original_link: 'missing' }), text: /配信曲一覧/
      assert_select 'nav[aria-label="現在地"] li[aria-current="page"]', text: '原曲紐付け'
    end

    test 'filters by status values and keeps the url values working' do
      artist = create_display_artist(name: 'Status Artist')
      missing_song = create_song(display_artist: artist, title: 'Status Missing Song')
      linked_song = create_song(display_artist: artist, title: 'Status Linked Song')
      linked_song.original_songs << create_original_song(title: 'Status Linked Original')

      get admin_karaoke_song_bulk_edit_path

      assert_includes response.body, missing_song.title
      assert_not_includes response.body, linked_song.title
      assert_select 'a[data-admin-status="missing"][aria-current="true"]'
      assert_select 'a[data-admin-status="linked"]:not([aria-current])'
      assert_select 'a[data-admin-status="all"]:not([aria-current])'

      get admin_karaoke_song_bulk_edit_path, params: { status: 'linked' }

      assert_includes response.body, linked_song.title
      assert_not_includes response.body, missing_song.title
      assert_select 'a[data-admin-status="linked"][aria-current="true"]'

      get admin_karaoke_song_bulk_edit_path, params: { status: 'all' }

      assert_includes response.body, linked_song.title
      assert_includes response.body, missing_song.title
      assert_select 'a[data-admin-status="all"][aria-current="true"]'

      get admin_karaoke_song_bulk_edit_path, params: { status: 'unknown' }

      assert_includes response.body, missing_song.title
      assert_not_includes response.body, linked_song.title
    end

    test 'searches the same fields as the song list and not the url' do
      artist = create_display_artist(name: 'Search Field Artist', name_reading: 'さーちあーてぃすと')
      title_song = create_song(display_artist: artist, title: 'Search Field Title', title_reading: 'ひらがなよみ', song_number: '1234-56', url: 'https://example.com/url-only-needle')
      other_song = create_song(display_artist: create_display_artist(name: 'Other Search Artist'), title: 'Search Other Song')
      linked_song = create_song(display_artist: artist, title: 'Search Linked Song')
      linked_song.original_songs << create_original_song(title: 'Search Original Needle')

      {
        'Field Title' => title_song,
        'ひらがなよみ' => title_song,
        'ヒラガナヨミ' => title_song,
        '1234-56' => title_song,
        'Field Artist' => title_song,
        'さーちあーてぃすと' => title_song
      }.each do |term, expected|
        # 検索語ごとに別の画面の読み込みなので、同じ形の問い合わせの繰り返しを N+1 と見なさないよう区切る
        Prosopite.finish
        Prosopite.scan
        get admin_karaoke_song_bulk_edit_path, params: { q: term }

        assert_includes response.body, expected.title, term
        assert_not_includes response.body, other_song.title, term
      end

      get admin_karaoke_song_bulk_edit_path, params: { q: 'url-only-needle' }

      assert_select 'tbody tr', 0

      get admin_karaoke_song_bulk_edit_path, params: { q: 'Original Needle', status: 'all' }

      assert_includes response.body, linked_song.title
      assert_not_includes response.body, title_song.title
      assert_select 'input[type="search"][name="q"][value="Original Needle"]'
    end

    # q や page に Hash や配列が来ても、無いものとして扱う（反映のあとの戻り先の URL を作るときに 500 にしない）
    test 'a hash or array in q, page or status is ignored' do
      song = create_song(title: 'Hash Param Song')

      get admin_karaoke_song_bulk_edit_path, params: { q: { x: '1' }, page: ['2'], status: { y: '1' } }

      assert_response :success
      assert_select 'input[type="search"][name="q"][value=""]'
      assert_includes response.body, song.title

      post admin_karaoke_song_bulk_edit_path(q: { x: '1' }, page: { y: '2' }), params: { mode: 'update', songs: { song.id => { original_songs: '' } } }

      assert_redirected_to admin_karaoke_song_bulk_edit_path(status: 'missing')
    end

    test 'preview form posts without turbo and the apply button asks for confirmation through turbo-confirm' do
      song = create_song(title: 'Confirm Attr Song')
      original_song = create_original_song(title: 'Confirm Attr Original')

      post admin_karaoke_song_bulk_edit_path, params: { mode: 'preview', songs: { song.id => { original_songs: original_song.title } } }

      assert_response :success
      assert_select 'form[method="post"][data-turbo="false"][data-action~="submit->confirm-submit#submit"]'
      # 横に流れる表の包み: パネル（グリッドの中で縮める min-w-0）の直下に影の包み、その中身は表だけ
      assert_select '.panel.min-w-0 > .scroll-shadow.overflow-x-auto[role="region"][tabindex="0"] > table[data-admin-bulk-edit-table]:only-child'
      assert_confirmation_prompt 'button.btn-warning[name="mode"][value="update"]', '配信曲の紐付けとURLをDBに反映します。チェック結果を確認済みですか？'
      assert_select 'button.btn-warning[name="mode"][value="update"][disabled]', false
      # チェック結果が反映待ちなので、移動の前に確かめる印を付ける
      assert_select 'form[data-controller~="bulk-edit"][data-admin-bulk-edit-pending]'
    end

    # プレビューの行はアーティスト名を出すので、アーティストはまとめて読む（行の数だけ読まない。N+1 は Prosopite が落とす）
    test 'a preview of songs by different artists reads the artists at once' do
      songs = Array.new(2) { |index| create_song(title: "先読みの曲#{index}", display_artist: create_display_artist(name: "先読みのアーティスト#{index}")) }
      original_song = create_original_song(title: 'Preload Original')

      post admin_karaoke_song_bulk_edit_path, params: { mode: 'preview', songs: songs.to_h { |song| [song.id, { original_songs: original_song.title }] } }

      assert_response :success
      assert_select '[data-admin-original-preview-row]', 2
    end

    test 'shows preview errors as alerts and keeps the page rendered with 422' do
      song = create_song(title: 'Preview Error Song')

      post admin_karaoke_song_bulk_edit_path, params: { mode: 'preview', songs: { song.id => { original_songs: 'Preview Unknown Original' } } }

      assert_response :unprocessable_content
      assert_select '[data-admin-original-preview-errors]', text: /Preview Unknown Original/
      assert_select 'button.btn-warning[name="mode"][value="update"][disabled]'
      # 反映できないチェックには、チェックした入力の印を付けない
      assert_select 'input[name="checked_input"]', 0
      # エラーでも表は送った値のまま描き直す（開いたときの値と比べても差が出ない）ので、移動の前に確かめる印を付ける
      assert_select 'form[data-controller~="bulk-edit"][data-admin-bulk-edit-pending]'
    end

    test 'changing the input after the check checks it again instead of applying it' do
      song = create_song(title: 'Changed After Check Song')
      checked_original = create_original_song(title: 'Changed After Check Checked')
      changed_original = create_original_song(title: 'Changed After Check Changed')

      post admin_karaoke_song_bulk_edit_path, params: { mode: 'preview', songs: { song.id => { original_songs: checked_original.title } } }
      checked_input = css_select('form[data-controller~="bulk-edit"] input[type="hidden"][name="checked_input"]').first['value']

      # チェックのあとで原曲を書き換えてから反映すると、確かめていない入力なので反映せずにチェックし直す
      post admin_karaoke_song_bulk_edit_path, params: { mode: 'update', checked_input:, songs: { song.id => { original_songs: changed_original.title } } }

      assert_response :conflict
      assert_empty song.reload.original_songs
      assert_select '[data-admin-flash="alert"]', text: /チェックのあとで入力が変わったので、反映せずにチェックし直しました/
      assert_select '[data-admin-original-preview-row] li', text: /Changed After Check Changed/
      rechecked_input = css_select('input[type="hidden"][name="checked_input"]').first['value']
      assert_not_equal checked_input, rechecked_input

      # チェックし直した入力のままなら反映する
      post admin_karaoke_song_bulk_edit_path, params: { mode: 'update', checked_input: rechecked_input, songs: { song.id => { original_songs: changed_original.title } } }

      assert_redirected_to admin_karaoke_song_bulk_edit_path(status: 'missing')
      assert_equal [changed_original], song.reload.original_songs.to_a
    end

    test 'when the changed input fails the check again, it asks to fix it instead of applying' do
      song = create_song(title: 'Changed To Error Song')
      checked_original = create_original_song(title: 'Changed To Error Checked')

      post admin_karaoke_song_bulk_edit_path, params: { mode: 'preview', songs: { song.id => { original_songs: checked_original.title } } }
      checked_input = css_select('input[type="hidden"][name="checked_input"]').first['value']

      post admin_karaoke_song_bulk_edit_path, params: { mode: 'update', checked_input:, songs: { song.id => { original_songs: 'Changed To Error Unknown' } } }

      assert_response :conflict
      assert_empty song.reload.original_songs
      # 反映ボタンは押せないので、「もう一度反映」ではなく「直してチェック」に案内する。エラーは改行のまま出す
      assert_select '[data-admin-flash="alert"] span.whitespace-pre-line', text: /エラーを直して、もう一度チェックしてください。\s+2行目: 原曲「Changed To Error Unknown」/
      assert_includes response.body, "もう一度チェックしてください。\n2行目"
      assert_select '[data-admin-flash="alert"]', text: /もう一度反映してください/, count: 0
      assert_select 'button[name="mode"][value="update"][disabled]'
      assert_select 'input[name="checked_input"]', 0
    end

    test 'a check with nothing to apply does not ask before leaving' do
      song = create_song(title: 'Pending Nothing Song')

      post admin_karaoke_song_bulk_edit_path, params: { mode: 'preview', songs: { song.id => { original_songs: '' } } }

      assert_response :success
      assert_select '[data-admin-original-preview]', text: /変更または確認対象の行はありません/
      assert_select 'form[data-controller~="bulk-edit"]:not([data-admin-bulk-edit-pending])'
      assert_select 'details[data-admin-bulk-tsv]:not([open])'
      # 変える行がなければ、反映は押せない。注意書きもそう言う
      assert_select 'button[name="mode"][value="update"][disabled]'
      assert_select '#admin-karaoke-song-bulk-update-note', text: /反映する変更はありません/
    end

    test 'a tsv check keeps the tsv so that applying it updates the songs in the tsv' do
      song = create_song(title: 'TSV Check Apply Song')
      original_song = create_original_song(title: 'TSV Check Apply Original')
      tsv = [KaraokeSongBulkEditor::COLUMNS.join("\t"),
             [song.id, song.karaoke_type, song.display_artist.name, song.title, original_song.title, 'https://youtube.example/tsv-check', '', '', '', '', ''].join("\t")].join("\n")

      post admin_karaoke_song_bulk_edit_path, params: { mode: 'preview', bulk_tsv: tsv }

      assert_response :success
      assert_empty song.reload.original_songs
      # 反映で同じ TSV を送るよう、欄に残して開いておく（空に戻していたので、反映は表の値＝DB の値で 0 件になっていた）
      assert_select 'details[data-admin-bulk-tsv][open] textarea[name="bulk_tsv"]', text: /TSV Check Apply Original/
      assert_select '#admin-karaoke-song-bulk-update-note', text: /TSVの内容でDBを更新します/
      assert_select '[data-admin-original-preview] p', text: /\ATSVの1件の楽曲を確認しました/
      assert_select 'form[data-controller~="bulk-edit"][data-admin-bulk-edit-pending]'

      post admin_karaoke_song_bulk_edit_path, params: { mode: 'update', bulk_tsv: css_select('textarea[name="bulk_tsv"]').first.text,
                                                        checked_input: css_select('input[name="checked_input"]').first['value'] }

      assert_redirected_to admin_karaoke_song_bulk_edit_path(status: 'missing')
      assert_equal [original_song], song.reload.original_songs.to_a
      assert_equal 'https://youtube.example/tsv-check', song.youtube_url
    end

    test 'a tsv check that fails keeps the tsv to fix and asks before leaving' do
      song = create_song(title: 'TSV Check Error Song')
      tsv = [KaraokeSongBulkEditor::COLUMNS.join("\t"),
             [song.id, song.karaoke_type, song.display_artist.name, song.title, 'Pending Unknown Original', '', '', '', '', '', ''].join("\t")].join("\n")

      post admin_karaoke_song_bulk_edit_path, params: { mode: 'preview', bulk_tsv: tsv }

      assert_response :unprocessable_content
      assert_select 'details[data-admin-bulk-tsv][open] textarea[name="bulk_tsv"]', text: /Pending Unknown Original/
      assert_select 'form[data-controller~="bulk-edit"][data-admin-bulk-edit-pending]'
    end

    test 'orders rows by artist name and then title' do
      later_artist = create_display_artist(name: 'Order B Artist')
      earlier_artist = create_display_artist(name: 'Order A Artist')
      create_song(display_artist: later_artist, title: 'Order Song A')
      create_song(display_artist: earlier_artist, title: 'Order Song Z')
      create_song(display_artist: earlier_artist, title: 'Order Song B')

      get admin_karaoke_song_bulk_edit_path, params: { q: 'Order' }

      assert_equal ['Order Song B', 'Order Song Z', 'Order Song A'], css_select('tbody tr td:nth-child(4) a').map(&:text)
    end

    test 'returns original song options for picker search' do
      original_song = create_original_song(title: 'Picker Search Original')

      get admin_karaoke_song_bulk_edit_original_song_options_path(q: 'Picker Search')

      assert_response :success
      payload = response.parsed_body
      assert_equal original_song.title, payload.first.fetch('title')
      assert_includes payload.first.fetch('label'), original_song.title
    end

    test 'an empty search offers to drop only the words and keeps the status' do
      create_song(title: '検索語と合わない曲')

      get admin_karaoke_song_bulk_edit_path, params: { status: 'all', q: '一致しない紐付け検索語' }

      assert_response :success
      assert_select 'tbody tr', 0
      assert_select 'div[tabindex="0"][role="region"]'
      assert_select '[data-admin-empty][role="status"] p', text: '「一致しない紐付け検索語」に一致する楽曲がありません'
      # 0 件の案内は影の包みの外（パネルの直下）。包みは flex なので、中にあると表の横の画面外に押し出される
      assert_select '.scroll-shadow [data-admin-empty]', 0
      assert_select '.panel > [data-admin-empty]'
      assert_select '[data-admin-empty] a[data-admin-clear="query"][href=?]', admin_karaoke_song_bulk_edit_path(status: 'all'), text: /検索語を外す/
    end

    # 紐付けを全部片付けたあと（反映すると同じ画面に戻る）は、失敗のように見せず、片付いたことを伝えてホームへ出す
    test 'when nothing is left to link it says so and leads home' do
      create_song(title: '紐付け済みの曲').original_songs << create_original_song(title: '片付いた原曲')

      get admin_karaoke_song_bulk_edit_path

      assert_response :success
      assert_select 'tbody tr', 0
      assert_select '[data-admin-empty] [data-admin-original-linking-done]', text: '原曲の紐付け待ちはありません'
      # 0 件の案内は影の包みの外（パネルの直下）。包みは flex なので、中にあると表の横の画面外に押し出される
      assert_select '.scroll-shadow [data-admin-empty]', 0
      assert_select '.panel > [data-admin-empty]'
      assert_select '[data-admin-empty] a[href=?]', admin_root_path, text: /ホームへ/
      assert_select '[data-admin-empty] [data-admin-clear]', 0

      get admin_karaoke_song_bulk_edit_path, params: { status: 'linked', q: '紐付け済み' }

      assert_select 'tbody tr', 1
      assert_select '[data-admin-empty]', 0
    end

    test 'labels pagination navigation' do
      artist = create_display_artist(name: 'Bulk Pagination Artist')
      101.times { |index| create_song(display_artist: artist, title: "Bulk Pagination Song #{index}") }

      get admin_karaoke_song_bulk_edit_path, params: { q: 'Bulk Pagination' }

      assert_response :success
      assert_select 'nav[aria-label="原曲紐付けのページ移動"] span[aria-current="page"]', text: %r{1 / 3}
      assert_select 'tbody tr', 50
      assert_select 'p', text: %r{表示中\s+50\s+/ 101 件}
      assert_select 'nav[aria-label="原曲紐付けのページ移動"] a[rel="next"][href=?]', admin_karaoke_song_bulk_edit_path(status: 'missing', q: 'Bulk Pagination', page: 2), text: /次へ/
      assert_select 'nav[aria-label="原曲紐付けのページ移動"] a[rel="prev"]', count: 0

      get admin_karaoke_song_bulk_edit_path, params: { q: 'Bulk Pagination', page: 3 }

      assert_select 'tbody tr', 1
      assert_select 'nav[aria-label="原曲紐付けのページ移動"] a[rel="prev"]', text: /前へ/
      assert_select 'nav[aria-label="原曲紐付けのページ移動"] a[rel="next"]', count: 0
    end

    test 'returns original song options with minor title notation differences' do
      original_song = create_original_song(title: '最後の一人は慣れてるから　～ Stone Goddess')

      get admin_karaoke_song_bulk_edit_original_song_options_path(q: '最後の一人は慣れてるから 〜Stone')

      assert_response :success
      payload = response.parsed_body
      assert_equal original_song.title, payload.first.fetch('title')
    end

    test 'resolves pasted original song text for picker' do
      original_song = create_original_song(title: 'Picker Resolve Original')

      post admin_karaoke_song_bulk_edit_resolve_original_songs_path, params: { text: "原曲: #{original_song.title}" }, as: :json

      assert_response :success
      payload = response.parsed_body
      assert_equal [original_song.title], payload.fetch('titles')
      assert_empty payload.fetch('errors')
    end

    test 'resolves pasted ampersand separated original song text for picker' do
      master_spark = create_original_song(title: '恋色マスタースパーク')
      dream_battle = create_original_song(title: '少女綺想曲　～ Dream Battle')

      post admin_karaoke_song_bulk_edit_resolve_original_songs_path,
           params: { text: '恋色マスタースパーク＆少女綺想曲 ～ Dream Battle' },
           as: :json

      assert_response :success
      payload = response.parsed_body
      assert_equal [master_spark.title, dream_battle.title], payload.fetch('titles')
      assert_empty payload.fetch('errors')
    end

    test 'resolves newline separated original song text for picker' do
      first_original_song = create_original_song(title: '改行貼り付け原曲1')
      second_original_song = create_original_song(title: '改行貼り付け原曲2')

      post admin_karaoke_song_bulk_edit_resolve_original_songs_path,
           params: { text: "#{first_original_song.title}\n#{second_original_song.title}" },
           as: :json

      assert_response :success
      payload = response.parsed_body
      assert_equal [first_original_song.title, second_original_song.title], payload.fetch('titles')
      assert_empty payload.fetch('errors')
    end

    test 'does not return partial picker resolution when a pasted original song is unknown' do
      create_original_song(title: 'Picker Known Original')

      post admin_karaoke_song_bulk_edit_resolve_original_songs_path,
           params: { text: 'Picker Missing Original / Picker Known Original' },
           as: :json

      assert_response :success
      payload = response.parsed_body
      assert_empty payload.fetch('titles')
      assert_equal ['Picker Missing Original', 'Picker Known Original'], payload.fetch('items').pluck('input_title')
      assert_equal ['Picker Missing Original', 'Picker Known Original'], payload.fetch('items').pluck('title')
      assert_equal [false, true], payload.fetch('items').pluck('exists')
      assert_equal '原曲「Picker Missing Original」が見つかりません。', payload.fetch('items').first.fetch('error')
      assert_equal 1, payload.fetch('errors').size
      assert_match(/Picker Missing Original/, payload.fetch('errors').first)
    end

    test 'returns original song candidates when picker resolution fails' do
      original_song = create_original_song(title: '少女綺想曲　～ Dream Battle')

      post admin_karaoke_song_bulk_edit_resolve_original_songs_path,
           params: { text: '少女綺想曲 Dream Battle Extra' },
           as: :json

      assert_response :success
      payload = response.parsed_body
      assert_empty payload.fetch('titles')
      assert_equal original_song.title, payload.fetch('items').first.fetch('candidates').first.fetch('title')
    end

    test 'updates visible form rows' do
      song = create_song(title: 'Controller Bulk Song')
      original_song = create_original_song(title: 'Controller Bulk Original')

      post admin_karaoke_song_bulk_edit_path, params: {
        songs: {
          song.id => {
            original_songs: original_song.title,
            youtube_url: 'https://youtube.example/controller',
            nicovideo_url: '',
            apple_music_url: '',
            youtube_music_url: '',
            spotify_url: '',
            line_music_url: ''
          }
        }
      }

      assert_redirected_to admin_karaoke_song_bulk_edit_path(status: 'missing')
      follow_redirect!
      assert_select '[data-admin-flash="notice"]', text: '更新が完了しました。更新件数: 1件、変更なし: 0件'
      assert_equal [original_song], song.reload.original_songs.to_a
      assert_equal 'https://youtube.example/controller', song.youtube_url
    end

    test 'previews multiple original song links without updating records' do
      song = create_song(display_artist: create_display_artist(karaoke_type: 'JOYSOUND', name: 'Controller Preview Artist'), title: 'Controller Preview Song')
      first_original_song = create_original_song(title: 'Controller Preview First')
      second_original_song = create_original_song(title: 'Controller Preview Second')

      post admin_karaoke_song_bulk_edit_path, params: {
        mode: 'preview',
        songs: {
          song.id => {
            original_songs: "#{first_original_song.title}/#{second_original_song.title}",
            youtube_url: 'https://youtube.example/preview'
          }
        }
      }

      assert_response :success
      assert_select 'section[data-admin-original-preview][aria-labelledby="admin-karaoke-song-bulk-preview-heading"] h2#admin-karaoke-song-bulk-preview-heading', text: '原曲紐付けチェック結果'
      assert_select '[data-admin-original-preview-row]', text: /Controller Preview Song/
      # 種別は表のバッジと同じ呼び名
      assert_select '[data-admin-original-preview-row] span.text-muted', text: 'JOYSOUND / Controller Preview Artist'
      assert_select '[data-admin-original-preview-row] li', text: /#{first_original_song.code}/
      assert_select '[data-admin-original-preview-row] li', text: /#{second_original_song.code}/
      assert_select '[data-admin-original-preview-row] li', text: /Controller Preview First/
      assert_select '[data-admin-original-preview-row] li', text: /Controller Preview Second/
      assert_select '#admin-karaoke-song-bulk-update-note', text: 'チェック結果を確認済みです。反映すると表示中の入力内容でDBを更新します。'
      assert_select 'button[name="mode"][value="update"][disabled]', false
      assert_empty song.reload.original_songs
      assert_equal '', song.youtube_url
    end

    test 'preview retains submitted original song and youtube url values in rendered fields' do
      song = create_song(title: 'Controller Preview Retains Song')
      first_original_song = create_original_song(title: 'Controller Preview Retains First')
      second_original_song = create_original_song(title: 'Controller Preview Retains Second')

      post admin_karaoke_song_bulk_edit_path, params: {
        mode: 'preview',
        songs: {
          song.id => {
            original_songs: "#{first_original_song.title}/#{second_original_song.title}",
            youtube_url: 'https://youtube.example/preview-retained'
          }
        }
      }

      assert_response :success
      assert_select 'input[name=?][value=?]', "songs[#{song.id}][original_songs]", "#{first_original_song.title}/#{second_original_song.title}"
      assert_select 'input[name=?][value=?]', "songs[#{song.id}][youtube_url]", 'https://youtube.example/preview-retained'
    end

    test 'preview shows submitted original song value instead of previously linked db value' do
      song = create_song(title: 'Controller Preview Already Linked Song', youtube_url: 'https://youtube.example/existing-before-clear')
      song.original_songs << create_original_song(title: 'Controller Preview Existing Original')
      replacement_original_song = create_original_song(title: 'Controller Preview Replacement Original')

      post admin_karaoke_song_bulk_edit_path, params: {
        mode: 'preview',
        status: 'all',
        songs: {
          song.id => {
            original_songs: replacement_original_song.title,
            youtube_url: ''
          }
        }
      }

      assert_response :success
      assert_select 'input[name=?][value=?]', "songs[#{song.id}][original_songs]", replacement_original_song.title
      assert_select 'input[name=?][value=?]', "songs[#{song.id}][youtube_url]", ''
    end

    test 'updates from pasted export tsv' do
      song = create_song(title: 'Controller TSV Song')
      original_song = create_original_song(title: 'Controller TSV Original')
      tsv = [
        KaraokeSongBulkEditor::COLUMNS.join("\t"),
        [
          song.id,
          song.karaoke_type,
          song.display_artist.name,
          song.title,
          original_song.title,
          '',
          '',
          'https://music.apple.example/controller',
          '',
          '',
          ''
        ].join("\t")
      ].join("\n")

      post admin_karaoke_song_bulk_edit_path, params: { bulk_tsv: tsv }

      assert_redirected_to admin_karaoke_song_bulk_edit_path(status: 'missing')
      assert_equal [original_song], song.reload.original_songs.to_a
      assert_equal 'https://music.apple.example/controller', song.apple_music_url
    end

    test 'updates from pasted tsv with Japanese column labels' do
      song = create_song(title: 'Controller Japanese TSV Song')
      original_song = create_original_song(title: 'Controller Japanese TSV Original')
      tsv = [
        KaraokeSongTsvColumns.labels(KaraokeSongBulkEditor::COLUMNS).join("\t"),
        [
          song.id,
          song.karaoke_type,
          song.display_artist.name,
          song.title,
          original_song.title,
          'https://youtube.example/japanese-header',
          '',
          '',
          '',
          '',
          ''
        ].join("\t")
      ].join("\n")

      post admin_karaoke_song_bulk_edit_path, params: { bulk_tsv: tsv }

      assert_redirected_to admin_karaoke_song_bulk_edit_path(status: 'missing')
      assert_equal [original_song], song.reload.original_songs.to_a
      assert_equal 'https://youtube.example/japanese-header', song.youtube_url
    end

    test 'redirects with errors when pasted tsv has unknown original song' do
      song = create_song(title: 'Controller Invalid TSV Song')
      tsv = [
        KaraokeSongBulkEditor::COLUMNS.join("\t"),
        [
          song.id,
          song.karaoke_type,
          song.display_artist.name,
          song.title,
          'Unknown Controller Original',
          'https://youtube.example/not-applied',
          '',
          '',
          '',
          '',
          ''
        ].join("\t")
      ].join("\n")

      post admin_karaoke_song_bulk_edit_path, params: { bulk_tsv: tsv }

      assert_redirected_to admin_karaoke_song_bulk_edit_path(status: 'missing')
      follow_redirect!
      assert_select '[data-admin-flash="alert"]', /Unknown Controller Original/
      assert_empty song.reload.original_songs
      assert_equal '', song.youtube_url
    end

    test 'sending back the rendered form after a check applies it without checking again' do
      song = create_song(title: 'Round Trip Song')
      original_song = create_original_song(title: 'Round Trip Original')

      get admin_karaoke_song_bulk_edit_path, params: { q: 'Round Trip Song' }
      action, fields = rendered_bulk_edit_form
      post action, params: fields.merge("songs[#{song.id}][original_songs]" => original_song.title, 'mode' => 'preview')

      assert_response :success
      # 描き直した画面のフォームをそのまま送ると、チェックした入力の印が一致して反映する（409 にならない）
      action, fields = rendered_bulk_edit_form
      assert_predicate fields['checked_input'], :present?
      post action, params: fields.merge('mode' => 'update')

      assert_response :redirect
      assert_equal [original_song], song.reload.original_songs.to_a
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
