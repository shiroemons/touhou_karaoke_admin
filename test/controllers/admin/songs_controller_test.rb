require 'test_helper'

module Admin
  class SongsControllerTest < ActionDispatch::IntegrationTest
    RESULTS_FRAME = { 'Turbo-Frame' => 'admin-results' }.freeze

    # --- 一覧 ---

    test 'the list is on the new layout with its own search bar and a results frame' do
      create_song(title: '一覧の曲')

      get admin_songs_path

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'form#admin-search[role="search"][data-turbo-frame="admin-results"][data-turbo-action="replace"]' do
        assert_select 'input[type="search"][name="q"][aria-keyshortcuts="/"]'
      end
      # 一覧の検索バーがあるので、ヘッダーの検索窓は出さない
      assert_select '[data-controller="global-search"]', 0
      # 配信曲は取り込みでだけ増えるので、追加の入口を出さない（権限が決める）
      assert_select '[data-admin-new-link]', 0
      # 配信URL編集へは Turbo で移る（表が広いので PC だけに出す）
      assert_select 'a[data-admin-header-link][href=?].md\:inline-flex:not([data-turbo])', admin_karaoke_song_delivery_url_bulk_edit_path
      assert_select 'turbo-frame#admin-results[target="_top"]' do
        assert_select 'table caption', text: /配信曲の一覧/
        assert_select '[role="region"][tabindex="0"][aria-labelledby="admin-list-caption"]'
        assert_select 'a.row-link', text: '一覧の曲'
      end
      assert_select 'nav[aria-label="現在地"] ol li[aria-current="page"]', text: '配信曲'
    end

    test 'a results frame request renders only the frame, with the same head as the page' do
      create_song(title: '枠だけの曲')
      get admin_songs_path
      page_head = head_elements

      get admin_songs_path(q: '枠だけ'), headers: RESULTS_FRAME

      # 枠の移動は履歴に積むので、Turbo がこの <head> を本体と突き合わせる（違うとスクロールが止まり、足りない meta は消される）
      assert_equal page_head, head_elements
      assert_select 'head [data-turbo-track="reload"]', 2
      assert_select 'head title', text: '配信曲 | 東方カラオケ管理'

      assert_response :success
      assert_select 'turbo-frame#admin-results', 1
      assert_select '.app-sidebar, .app-header, form#admin-search', 0
      assert_select 'a.row-link', text: '枠だけの曲'
      # 条件は検索窓のフォームに紐づく hidden で持つ（検索語は入れない。検索窓そのものが持つ）
      assert_select 'input[type="hidden"][form="admin-search"][name="q"]', 0
    end

    test 'the list stays within its query budget' do
      Prosopite.pause do
        artist = create_display_artist
        original_song = create_original_song
        3.times { |index| create_song(display_artist: artist, title: "件数 #{index}").original_songs = [original_song] }
      end

      assert_admin_list_query_budget(admin_songs_path, frame_path: admin_songs_path(q: '件数', filters: { karaoke_type: 'dam' }))
    end

    test 'a search narrows the list and shows both counts and a removable search chip' do
      create_song(title: '紅楼夢の曲')
      create_song(title: '別の曲')

      get admin_songs_path(q: '紅楼夢'), headers: RESULTS_FRAME

      assert_select '[data-admin-list-count="1"]', text: /全2件中.*1件/m
      assert_select '[data-admin-active-condition="検索語: 紅楼夢"]' do |nodes|
        assert_equal '検索語: 紅楼夢 を外す', nodes.first['aria-label']
      end
      # 検索語を外すボタンは、検索窓に打ってある語を入れ直さない
      assert_select 'form[data-search-input-skip] [data-admin-active-condition="検索語: 紅楼夢"]'
      assert_select 'a.row-link', count: 1, text: '紅楼夢の曲'
    end

    test 'the kind segment marks the chosen kind as pressed' do
      create_song(title: 'DAM の曲')

      get admin_songs_path(filters: { karaoke_type: 'dam' }), headers: RESULTS_FRAME

      assert_select '[role="group"][aria-label="種別"]' do
        assert_select 'button[aria-pressed="true"][data-admin-segment="DAM"]'
        assert_select 'button[aria-pressed="false"][data-admin-segment="全種別"]'
      end
    end

    test 'the missing-original chip shows its count and toggles' do
      create_song(title: '原曲なし')

      get admin_songs_path, headers: RESULTS_FRAME
      assert_select 'button[aria-pressed="false"][data-admin-chip="原曲未紐付け"]', text: /1/

      get admin_songs_path(filters: { original_link: 'missing' }), headers: RESULTS_FRAME
      assert_select 'button[aria-pressed="true"][data-admin-chip="原曲未紐付け"]'
      # 押すと外れる（同じボタンの行き先には、その条件が入っていない）
      assert_select 'form:has(button[data-admin-chip="原曲未紐付け"]) input[name="filters[original_link]"]', 0
    end

    test 'the missing-original chip hides when nothing is missing' do
      create_song.original_songs = [create_original_song]

      get admin_songs_path, headers: RESULTS_FRAME

      assert_select '[data-admin-chip="原曲未紐付け"]', 0
      assert_select '[data-admin-chip="直近7日の追加"]'
    end

    test 'sortable headers hold a button and only the sorted column has aria-sort' do
      create_song

      get admin_songs_path(sort: 'title', direction: 'asc'), headers: RESULTS_FRAME

      assert_select 'th[scope="col"][aria-sort="ascending"] button[data-admin-sort="title"]'
      assert_select 'th[aria-sort]', 1
      # もう一度押すと降順
      assert_select 'form:has(button[data-admin-sort="title"]) input[name="direction"][value="desc"]'
      assert_select 'th[scope="col"]:not([aria-sort]) button[data-admin-sort="created_at"]'
    end

    test 'the list shows fifty songs per page with next and previous links' do
      Prosopite.pause do
        artist = create_display_artist
        51.times { |index| create_song(display_artist: artist, title: format('ページ %02d', index)) }
      end

      get admin_songs_path, headers: RESULTS_FRAME
      assert_select 'tbody tr', 50
      assert_select '[data-admin-pagination] a[rel="next"][data-turbo-frame="admin-results"]'

      get admin_songs_path(page: 2), headers: RESULTS_FRAME
      assert_select 'tbody tr', 1
      assert_select '[data-admin-pagination] a[rel="prev"]'
    end

    test 'a rewritten URL with unknown or mistyped conditions still shows the list' do
      create_song(title: 'URL を書き換えた曲')

      get admin_songs_path(filters: { original_category: ['touhou_arrange'], karaoke_type: { a: 'b' }, unknown: 'x' }, page: '99999999999999999999')

      assert_response :success
      # 配列で来た 1 つの値は選択肢 1 つとして読み、形の合わない値と知らない名前は捨てる
      assert_select '[data-admin-active-condition]', 1
      assert_select '[data-admin-active-condition="分類: 東方アレンジ"]'
      assert_select '[data-admin-segment="全種別"][aria-pressed="true"]'
    end

    test 'a reference condition narrows by id and names the record it points at' do
      artist = create_display_artist(name: '参照のアーティスト')
      create_song(display_artist: artist, title: '参照の曲')
      create_song(title: '別のアーティストの曲')

      get admin_songs_path(filters: { display_artist_id: artist.id })

      assert_select 'a.row-link', text: '参照の曲'
      assert_select 'a.row-link', text: '別のアーティストの曲', count: 0
      assert_select '[data-admin-active-condition="アーティスト: 参照のアーティスト"]'

      # 形の合わない値は捨てる（全件に戻る）
      get admin_songs_path(filters: { display_artist_id: "x'; DROP" }), headers: RESULTS_FRAME
      assert_select 'a.row-link', text: '別のアーティストの曲'
      assert_select '[data-admin-active-condition]', 0
    end

    test 'a reference condition can narrow through a join table, like songs by an original song' do
      original_song = create_original_song(title: '参照の原曲')
      create_song(title: '原曲を使う曲').original_songs = [original_song]
      create_song(title: '原曲を使わない曲')

      get admin_songs_path(filters: { original_song_code: original_song.code }), headers: RESULTS_FRAME

      assert_select 'a.row-link', text: '原曲を使う曲'
      assert_select 'a.row-link', text: '原曲を使わない曲', count: 0
      assert_select '[data-admin-active-condition="原曲: 参照の原曲"]'
    end

    # 検索窓のない一覧（原作・配信機種）の動き。配信曲の定義を差し替えて確かめる
    test 'a list without a search box keeps the header search' do
      song = Admin::ResourceRegistry.fetch(:song)
      variant = song.with(list: song.list.with(searchable: false))
      fetch = Admin::ResourceRegistry.method(:fetch)

      begin
        Admin::ResourceRegistry.define_singleton_method(:fetch) { |key| key.to_s == 'song' ? variant : fetch.call(key) }
        get admin_songs_path
      ensure
        Admin::ResourceRegistry.define_singleton_method(:fetch, fetch)
      end

      assert_response :success
      assert_select 'form#admin-search', 0
      assert_select '[data-controller="global-search"]'
      assert_select '[data-controller="search-input"] turbo-frame#admin-results'
      assert_select 'nav[data-admin-list-tabs]', 0
    end

    test 'a page beyond the last one shows the last page' do
      Prosopite.pause { 51.times { |i| create_song(title: format('ページの曲 %02d', i)) } }

      get admin_songs_path(page: '99999999999999999999'), headers: RESULTS_FRAME

      assert_response :success
      assert_select 'tbody tr', 1
      assert_select '[data-admin-pagination] a[rel="prev"]'
    end

    test 'the title cell repeats the song number for phones, where the number column is hidden' do
      song = create_song(song_number: '1234-56')

      get admin_songs_path, headers: RESULTS_FRAME

      assert_select "tr[data-admin-record='#{song.id}'] [data-admin-song-number].md\\:hidden", text: '1234-56'
      assert_select 'th.hidden.md\\:table-cell', text: /曲番号/
    end

    # 管理画面に JSON の一覧はない。拡張子（ルート）とクエリ（コントローラー）での形式の指定は、テンプレートを探して 500 にならず断る
    test 'the list does not answer with another format' do
      get '/admin/songs.json'

      assert_response :not_found

      get '/admin/songs?format=json'

      assert_response :not_found
    end

    test 'an unlinked song links to the original-song screen with its title' do
      song = create_song(title: '紐付け待ち')

      get admin_songs_path, headers: RESULTS_FRAME

      # 原曲紐付けは PC 専用なので、リンクは md 以上だけ。スマホは押せないバッジにして、行のリンクで詳細へ行かせる
      assert_select "tr[data-admin-record='#{song.id}'] a[data-admin-original-missing].hidden.md\\:inline-flex[href=?]", admin_karaoke_song_bulk_edit_path(q: '紐付け待ち')
      assert_select "tr[data-admin-record='#{song.id}'] span[data-admin-original-missing-mobile].md\\:hidden", text: /未紐付け/
      # md〜lg は原曲の列が狭いので、チップは印だけ（文字は読み上げにだけ残す）
      assert_select "tr[data-admin-record='#{song.id}'] a[data-admin-original-missing] span.md\\:max-lg\\:sr-only", text: '未紐付け'
      assert_select "tr[data-admin-record='#{song.id}'] a.row-link[href=?]", admin_song_path(song)
    end

    test 'a linked song shows its first original song and how many more' do
      song = create_song
      song.original_songs = [create_original_song(title: '最初の原曲'), create_original_song(title: '二つ目の原曲')]

      get admin_songs_path, headers: RESULTS_FRAME

      assert_select "tr[data-admin-record='#{song.id}'] [data-admin-original-linked]" do
        assert_select '[data-admin-more-count="1"] [aria-hidden="true"]', text: '+1'
        assert_select '[data-admin-more-count="1"] .sr-only', text: 'ほか1曲'
      end
    end

    test 'the services cell shows two services and folds the rest into +N' do
      song = create_song(youtube_url: 'https://www.youtube.com/watch?v=a', nicovideo_url: 'https://www.nicovideo.jp/watch/sm1',
                         apple_music_url: 'https://music.apple.com/a', spotify_url: 'https://open.spotify.com/track/a',
                         line_music_url: 'https://music.line.me/a')

      get admin_songs_path, headers: RESULTS_FRAME

      assert_select "tr[data-admin-record='#{song.id}'] [data-admin-services='5']" do
        assert_select '.badge', 2
        assert_select '[data-admin-more-count="3"] [aria-hidden="true"]', text: '+3'
        assert_select '[data-admin-more-count="3"] .sr-only', text: /\Aほかに.*Spotify・LINE MUSIC\z/
      end
    end

    test 'an empty search offers the same words on the other lists' do
      get admin_songs_path(q: '見つからない語'), headers: RESULTS_FRAME

      assert_select '[data-admin-empty]' do
        assert_select 'button[data-admin-clear="query"]', text: '検索語を外す'
        assert_select 'a[data-admin-empty-link="dam_song"][href=?]', admin_dam_songs_path(q: '見つからない語')
        assert_select 'a[data-admin-empty-link="joysound_music_post"]'
      end
    end

    test 'an empty result with filters offers dropping only the filters and keeps the search words' do
      create_song(title: '残す検索語の曲', karaoke_type: 'DAM')

      get admin_songs_path(q: '残す検索語', filters: { karaoke_type: 'joysound' }), headers: RESULTS_FRAME

      assert_select '[data-admin-empty]' do
        assert_select 'form:has(button[data-admin-clear="filters"]) input[type="hidden"][name="q"][value=?]', '残す検索語'
        assert_select 'form:has(button[data-admin-clear="filters"]) input[name^="filters"]', 0
        assert_select 'button[data-admin-clear="query"]', 0
      end
    end

    test 'the header offers the delivery URL editor on PC and the operations menu' do
      get admin_songs_path

      assert_select 'a.hidden.md\\:inline-flex[href=?]', admin_karaoke_song_delivery_url_bulk_edit_path, text: '配信URL編集'
      assert_select '[data-admin-operations-menu]' do
        assert_select 'a[data-admin-operation-link="export_songs"][href=?]', operation_admin_songs_path(operation: 'export_songs')
      end
    end

    # --- 詳細・編集 ---

    test 'the detail page shows the song, its originals and a way back to the same list' do
      song = create_song(title: '詳細の曲', youtube_url: 'https://youtube.example/v')
      song.original_songs = [create_original_song(title: '詳細の原曲')]
      get admin_songs_path(q: '詳細')

      get admin_song_path(song)

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'h1', text: '詳細の曲'
      assert_select '[data-admin-detail-originals="1"]', text: /詳細の原曲/
      # 原曲は、名前を打つ欄ではなく、一括編集と同じ原曲ピッカーで選ぶ。付いている曲では「原曲を変更」で開く
      assert_select '[data-admin-original-songs-form]:not([open]) summary', text: '原曲を変更'
      assert_select 'form[action=?][data-controller="original-song-picker"]', original_songs_admin_song_path(song) do
        assert_select '[data-admin-original-song-picker] input[type="hidden"][name="original_songs"][value="詳細の原曲"]'
        assert_select 'label[for="admin-original-song-search"]'
        assert_select 'input#admin-original-song-search[role="combobox"][data-admin-original-song-search][aria-controls="admin-original-song-picker-detail-options"]'
        assert_select 'input[type="text"][name="original_songs"]', 0
      end
      assert_select '[data-admin-detail-services="1"]' do
        assert_select 'dt', text: 'YouTube'
        assert_select 'a[href="https://youtube.example/v"][rel="noopener"]'
      end
      assert_select 'nav[aria-label="現在地"] a[href=?]', admin_songs_path(q: '詳細', anchor: "record-#{song.id}")
      # 外部リンクの編集は、外部リンクの欄から入る（見出しの下に置くと、読み取り専用の配信ページ URL を直すボタンに見える）
      assert_select '[data-admin-detail-services] a[href=?]', edit_admin_song_path(song), text: /外部リンクを編集/
      assert_select 'a[href=?]', edit_admin_song_path(song), count: 1
      # 切り替え済みの画面（アーティスト・原曲）へは Turbo で移る（まだの画面へのリンクは records_helper_test で確かめる）
      assert_select 'a[href=?]:not([data-turbo])', admin_display_artist_path(song.display_artist)
      assert_select 'a[href=?]:not([data-turbo])', admin_original_song_path(song.original_songs.first)
      # 配信曲は削除できない（権限が許さない）ので、削除のボタンを出さない
      assert_select 'form[data-admin-delete-confirmation]', 0
    end

    # 埋め込めるリンクはプレーヤーも出す。リンクはそのまま残し、URL をコピーできる。プレーヤーは画面に見えるまで読み込まない
    test 'the detail page embeds the players of the links and keeps the links' do
      song = create_song(title: '埋め込みの曲', youtube_url: 'https://www.youtube.com/watch?v=D1HAsA0_tBQ',
                         youtube_music_url: 'https://music.youtube.com/watch?v=Ep7RPVcQVxY',
                         spotify_url: 'https://open.spotify.com/track/1pG5tdUY3ohex2yLvGn6hn', apple_music_url: 'https://music.example/1')

      get admin_song_path(song)

      assert_select '[data-admin-detail-services="4"] dd button[data-controller="clipboard"]', 4
      assert_select 'dd a[href="https://www.youtube.com/watch?v=D1HAsA0_tBQ"]'
      # 形の分からない URL（Apple Music）は、リンクだけ
      assert_select '[data-admin-detail-players="3"] > li > iframe:not([src])', 3 do |iframes|
        assert_equal(['YouTube: 埋め込みの曲', 'YouTube Music: 埋め込みの曲', 'Spotify: 埋め込みの曲'], iframes.pluck('title'))
        assert_equal 'https://www.youtube-nocookie.com/embed/D1HAsA0_tBQ', iframes.first['data-player-src']
        assert_equal iframes.size, iframes.pluck('id').uniq.size
      end
      # プレビューの置き場は、ページに 1 つ
      assert_select '#admin-link-preview[popover="manual"]', 1
    end

    test 'the detail page embeds the same video only once' do
      song = create_song(youtube_url: 'https://www.youtube.com/watch?v=D1HAsA0_tBQ', youtube_music_url: 'https://music.youtube.com/watch?v=D1HAsA0_tBQ')

      get admin_song_path(song)

      assert_select '[data-admin-detail-services="2"]'
      assert_select '[data-admin-detail-players="1"] > li', text: 'YouTube / YouTube Music', count: 1
    end

    test 'the admin pages only let the known hosts into a frame' do
      get admin_song_path(create_song)

      frame_src = response.headers['Content-Security-Policy'][/frame-src ([^;]+)/, 1].split
      assert_equal LinkPreview::FRAME_HOSTS.map { |host| "https://#{host}" }, frame_src
      assert_select '[data-admin-detail-players]', 0
    end

    # いちばん多い仕事は未紐付けの曲に原曲を付けることなので、未紐付けなら原曲ピッカーを最初から開いておく
    test 'the detail page opens the original song picker for a song without originals' do
      song = create_song(title: '未紐付けの詳細の曲')

      get admin_song_path(song)

      assert_select '[data-admin-detail-originals="0"] [data-admin-status="partial"]', text: /未紐付け/
      assert_select '[data-admin-original-songs-form][open] [data-admin-original-song-picker] input[type="hidden"][name="original_songs"][value=""]'
    end

    # 配信機種は件数を見出しに出し、1 機種を 1 つのグレーのタグにする（「・」でつながず、種別の色にもしない）。並びは表示順の大きい順
    test 'the detail page lists the delivery models one per item with their count' do
      song = create_song
      older = create_delivery_model(name: '古いテスト機種')
      newer = create_delivery_model(name: '新しいテスト機種')
      song.karaoke_delivery_models = [older, newer]

      get admin_song_path(song)

      assert_select 'dt', text: '配信機種（2）'
      assert_select '[data-admin-detail-delivery-models] .kind-badge', 0
      assert_select '[data-admin-detail-delivery-models="2"] > li.badge.badge-ghost', 2 do |items|
        assert_equal %w[新しいテスト機種 古いテスト機種], items.map(&:text)
      end
    end

    test 'the detail page marks a song without originals' do
      song = create_song

      get admin_song_path(song)

      assert_select '[data-admin-detail-originals="0"] [data-admin-status="partial"]', text: /未紐付け/
      assert_select '[data-admin-detail-services="0"] dt', false
      assert_select '[data-admin-detail-services="0"]', text: /未設定/
      # 未設定の欄からも、そのまま設定へ進める
      assert_select '[data-admin-detail-services="0"] a[href=?]', edit_admin_song_path(song), text: /外部リンクを編集/
    end

    test 'the edit page saves the service URLs and returns to the detail' do
      song = create_song

      get edit_admin_song_path(song)
      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'input[name="song[youtube_url]"]'
      assert_select 'input[name="song[title]"]', 0
      # 入力欄には、一括編集の表と同じ URL の形の例を出す
      Admin::KaraokeSongBulkEditor::URL_COLUMNS.each do |column|
        assert_select 'input[name=?][placeholder=?]', "song[#{column}]", Admin::KaraokeSongUrlPlaceholderHelper::URL_PLACEHOLDERS.fetch(column)
      end

      patch admin_song_path(song), params: { song: { spotify_url: 'https://spotify.example/t' } }
      assert_redirected_to admin_song_path(song)
      follow_redirect!
      assert_select '[data-admin-flash="notice"]'
      assert_equal 'https://spotify.example/t', song.reload.spotify_url
    end

    test 'original_songs action links a resolved original song and redirects to show' do
      song = create_song(youtube_url: 'https://youtube.example/keep')
      original_song = create_original_song(title: 'Controller Link Original')

      assert_difference -> { Admin::ChangeLog.count }, 1 do
        patch original_songs_admin_song_path(song), params: { original_songs: original_song.title }
      end

      assert_redirected_to admin_song_path(song)
      follow_redirect!
      assert_select '[data-admin-flash="notice"][role="status"]', text: '原曲紐付けを更新しました。'
      song.reload
      assert_equal [original_song], song.original_songs.to_a
      assert_equal 'https://youtube.example/keep', song.youtube_url
    end

    test 'original_songs action replaces existing links with the submitted chip set' do
      existing_original_song = create_original_song(title: 'Existing Controller Original')
      additional_original_song = create_original_song(title: 'Additional Controller Original')
      song = create_song
      song.original_songs = [existing_original_song]

      patch original_songs_admin_song_path(song), params: {
        original_songs: "#{existing_original_song.title}/#{additional_original_song.title}"
      }

      assert_redirected_to admin_song_path(song)
      assert_equal [existing_original_song.code, additional_original_song.code].sort, song.reload.original_songs.map(&:code).sort
    end

    test 'original_songs action redirects with an alert when a title cannot be resolved' do
      song = create_song

      patch original_songs_admin_song_path(song), params: { original_songs: 'Missing Controller Original' }

      assert_redirected_to admin_song_path(song)
      follow_redirect!
      assert_select '[data-admin-flash="alert"][role="alert"]', text: /Missing Controller Original/
      assert_empty song.reload.original_songs
    end

    # 見つからない原曲名は flash に入る。極端に長い入力でも、cookie の上限（4KB）を超えて 500 にしない
    test 'original_songs action with a very long unknown input still redirects with a shortened alert' do
      song = create_song

      patch original_songs_admin_song_path(song), params: { original_songs: Array.new(300) { |index| "存在しない原曲#{index}" }.join('/') }

      assert_redirected_to admin_song_path(song)
      follow_redirect!
      assert_select '[data-admin-flash="alert"]', text: /存在しない原曲0.*…/m
    end

    # --- 操作ページ ---

    test 'the export page targets the list conditions it came from' do
      create_song(title: 'エクスポート対象')
      create_song(title: '対象外')
      get admin_songs_path(q: 'エクスポート', filters: { karaoke_type: 'dam', unknown: 'x' })

      get operation_admin_songs_path(operation: 'export_songs')

      assert_response :success
      assert_select 'form[data-turbo="false"][action=?]', operation_admin_songs_path(operation: 'export_songs') do
        assert_select 'input[type="hidden"][name="q"][value="エクスポート"]'
        assert_select 'input[type="hidden"][name="filters[karaoke_type]"][value="dam"]'
        assert_select 'input[type="hidden"][name="filters[unknown]"]', 0
        assert_select '[data-admin-operation-target="1"]', text: /いまの条件/
        assert_select '[data-admin-operation-condition]', text: '検索語: エクスポート'
        assert_select '[data-admin-operation-condition]', text: 'カラオケ種別: DAM'
        assert_select 'button[type="submit"]', text: /書き出す/
      end
    end

    test 'the export page keeps the list order, and the export follows it' do
      create_song(title: 'エクスポートB', created_at: 2.days.ago)
      create_song(title: 'エクスポートA', created_at: 1.day.ago)
      get admin_songs_path(q: 'エクスポート', sort: 'title', direction: 'asc')

      get operation_admin_songs_path(operation: 'export_songs')

      assert_select 'input[type="hidden"][name="sort"][value="title"]'
      assert_select 'input[type="hidden"][name="direction"][value="asc"]'

      # 既定（追加日の新しい順）ではなく、タイトルの昇順で書き出す
      post operation_admin_songs_path(operation: 'export_songs'), params: { q: 'エクスポート', sort: 'title', direction: 'asc' }

      assert_operator response.body.index('エクスポートA'), :<, response.body.index('エクスポートB')
    end

    test 'an unknown sort in the list is not carried to the export page' do
      get admin_songs_path(sort: 'url', direction: 'asc')

      get operation_admin_songs_path(operation: 'export_songs')

      assert_select 'input[type="hidden"][name="sort"]', 0
      assert_select 'input[type="hidden"][name="direction"]', 0
    end

    test 'exporting with the list conditions downloads only the matching songs' do
      create_song(title: 'エクスポート対象')
      create_song(title: '対象外')

      post operation_admin_songs_path(operation: 'export_songs'), params: { q: 'エクスポート' }

      assert_response :success
      assert_includes response.body, 'エクスポート対象'
      assert_not_includes response.body, '対象外'
    end

    test 'an operation with a confirmation asks with the description as detail' do
      get operation_admin_songs_path(operation: 'update_dam_delivery_models')

      assert_response :success
      assert_select 'button[type="submit"][data-admin-confirm-detail]', text: /実行する/
      assert_confirmation_prompt 'button[type="submit"]', '外部サイトへアクセスしてDAM配信機種を再同期します。実行しますか？'
      assert_select 'input[type="hidden"][name="operation_progress_id"]', 1
    end

    test 'starting a background operation comes back to its page and follows the progress' do
      post operation_admin_songs_path(operation: 'update_dam_delivery_models'), params: { operation_progress_id: (progress_id = SecureRandom.uuid) }

      assert_response :see_other
      assert_redirected_to operation_admin_songs_path(operation: 'update_dam_delivery_models', operation_progress_id: progress_id)
      follow_redirect!
      assert_select '[data-admin-operation-progress] [data-controller="progress-poll"]' do
        assert_select "turbo-frame#admin-progress-#{progress_id} [data-admin-progress=\"queued\"]"
      end
    end

    test 'the progress of an operation answers the progress frame as HTML' do
      progress_id = SecureRandom.uuid
      Admin::OperationProgress.enqueue!(progress_id, label: '開始待ち')

      get operation_progress_admin_songs_path(operation: 'update_dam_delivery_models', operation_progress_id: progress_id),
          headers: { 'Turbo-Frame' => "admin-progress-#{progress_id}" }
      assert_response :success
      assert_select "turbo-frame#admin-progress-#{progress_id} [data-admin-progress=queued]"

      # 枠の外からの呼び出しにも同じ部分 HTML を返す（JSON の口はない）
      get operation_progress_admin_songs_path(operation: 'update_dam_delivery_models', operation_progress_id: progress_id)
      assert_equal 'text/html', response.media_type
      assert_select "turbo-frame#admin-progress-#{progress_id} [data-admin-progress=queued]"
    end

    test 'an unknown progress stops the frame from polling' do
      get operation_progress_admin_songs_path(operation: 'update_dam_delivery_models', operation_progress_id: SecureRandom.uuid),
          headers: { 'Turbo-Frame' => 'admin-progress-x' }

      assert_response :success
      assert_select '[data-admin-progress="unknown"]'
    end

    # 操作の名前を変えてデプロイしたあとも、開いたままの進捗の画面が 500 を読み直し続けないようにする
    test 'an unknown operation also answers the progress as unknown' do
      %w[nope 999].each do |operation|
        get operation_progress_admin_songs_path(operation:, operation_progress_id: SecureRandom.uuid), headers: { 'Turbo-Frame' => 'admin-progress-x' }

        assert_response :success
        assert_select '[data-admin-progress="unknown"]'
      end
    end

    # ほかのリソースの操作名や、範囲の外の番号は、ジョブを積まずに断る
    test 'an operation of another resource or an out of range number is refused without a job' do
      %w[fetch_dam_touhou_songs 999].each do |operation|
        assert_no_enqueued_jobs do
          post operation_admin_songs_path(operation:)
        end

        assert_redirected_to admin_songs_path
        assert_equal '指定されたアクションは見つかりません。', flash[:alert]
      end
    end

    test 'a finished operation shows its result without polling' do
      progress_id = SecureRandom.uuid
      Admin::OperationProgress.enqueue!(progress_id, label: '開始待ち')
      Admin::OperationProgress.complete!(progress_id, label: '再同期しました', detail: '12 件を更新')

      get operation_admin_songs_path(operation: 'update_dam_delivery_models', operation_progress_id: progress_id)

      assert_select '[data-admin-operation-progress] [data-admin-progress-detail]', text: '12 件を更新'
      assert_select '[data-controller="progress-poll"]', 0
    end

    private

    # <head> の中身。csrf のトークンは描くたびに変わるので名前だけ比べる
    def head_elements
      css_select('head > *').map { |element| element['name'] == 'csrf-token' ? 'csrf-token' : element.to_html }
    end
  end
end
