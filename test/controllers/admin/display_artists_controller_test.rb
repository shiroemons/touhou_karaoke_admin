require 'test_helper'

module Admin
  class DisplayArtistsControllerTest < ActionDispatch::IntegrationTest
    RESULTS_FRAME = { 'Turbo-Frame' => 'admin-results' }.freeze

    # --- 一覧 ---

    test 'the list is on the new layout with its own search bar and a results frame' do
      create_display_artist(name: '一覧のアーティスト')

      get admin_display_artists_path

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'form#admin-search[role="search"] input[type="search"][name="q"]'
      assert_select 'input[type="search"][placeholder=?]', 'アーティスト名・読み'
      assert_select 'turbo-frame#admin-results[target="_top"]' do
        assert_select 'table caption', text: /アーティストの一覧/
        assert_select 'a.row-link', text: '一覧のアーティスト'
      end
      assert_select 'nav[aria-label="現在地"] ol li[aria-current="page"]', text: 'アーティスト'
    end

    test 'the list stays within its query budget' do
      Prosopite.pause do
        3.times do |index|
          artist = create_display_artist(name: "予算 #{index}")
          create_song(display_artist: artist)
          Circle.create!(name: "予算サークル #{index}").display_artists << artist
        end
      end

      assert_admin_list_query_budget(admin_display_artists_path, frame_path: admin_display_artists_path(q: '予算', filters: { karaoke_type: 'dam' }))
    end

    test 'a results frame request renders only the frame' do
      create_display_artist(name: '枠だけ')

      get admin_display_artists_path(q: '枠だけ'), headers: RESULTS_FRAME

      assert_response :success
      assert_select '.app-sidebar, .app-header, form#admin-search', 0
      assert_select 'a.row-link', text: '枠だけ'
    end

    test 'a row shows the reading, circle chips, kind and the song count link' do
      artist = create_display_artist(name: '列のアーティスト', name_reading: 'れつ')
      Circle.create!(name: 'サークルA').display_artists << artist
      Circle.create!(name: 'サークルB').display_artists << artist
      Prosopite.pause { 2.times { create_song(display_artist: artist) } }

      get admin_display_artists_path, headers: RESULTS_FRAME

      assert_select "tr[data-admin-record='#{artist.id}']" do
        assert_select 'a.row-link', text: '列のアーティスト'
        assert_select 'span', text: 'れつ'
        assert_select '[data-admin-circles="2"] .badge', 2
        assert_select '[data-admin-kind="dam"]'
        assert_select 'a[data-admin-songs-link][href=?]', admin_songs_path(filters: { display_artist_id: artist.id }), text: '2'
      end
    end

    test 'circles come in the order they were linked, in the row and on the detail page' do
      artist = create_display_artist
      first = Circle.create!(name: 'ZZZ 先に紐付け')
      later = Circle.create!(name: 'AAA 後から紐付け')
      DisplayArtistsCircle.create!(display_artist: artist, circle: first, created_at: 2.days.ago)
      DisplayArtistsCircle.create!(display_artist: artist, circle: later, created_at: 1.day.ago)

      get admin_display_artists_path, headers: RESULTS_FRAME
      badges = css_select("tr[data-admin-record='#{artist.id}'] [data-admin-circles] .badge")
      assert_equal([first.name, later.name], badges.map { |badge| badge.text.strip })

      get admin_display_artist_path(artist)
      assert_equal [first.name, later.name], css_select('[data-admin-detail-circles] li a').map(&:text)
      assert_equal([first.id, later.id], css_select('[data-circle-picker-chip] input[name="circles[ids][]"]').pluck('value'))
    end

    test 'a row without circles, reading or songs shows the plain markers' do
      artist = create_display_artist

      get admin_display_artists_path, headers: RESULTS_FRAME

      assert_select "tr[data-admin-record='#{artist.id}']" do
        assert_select '[data-admin-reading-missing]', text: '読みなし'
        assert_select '[data-admin-status="partial"]', text: /未設定/
        assert_select 'a[data-admin-songs-link]', 0
      end
    end

    test 'the kind segment narrows the list' do
      create_display_artist(name: 'DAM の人', karaoke_type: 'DAM')
      create_display_artist(name: 'JOY の人', karaoke_type: 'JOYSOUND')

      get admin_display_artists_path(filters: { karaoke_type: 'joysound' }), headers: RESULTS_FRAME

      assert_select '[role="group"][aria-label="種別"]' do
        assert_select 'button[aria-pressed="true"][data-admin-segment="JOYSOUND"]'
        assert_select 'button[data-admin-segment="全種別"]'
      end
      assert_select 'a.row-link', text: 'JOY の人'
      assert_select 'a.row-link', text: 'DAM の人', count: 0
    end

    test 'the circle-missing chip counts artists with songs and no circle, and the reading chip toggles' do
      missing = create_display_artist(name: 'サークルなし', name_reading: '')
      create_song(display_artist: missing)
      with_circle = create_display_artist(name: 'サークルあり', name_reading: 'あり')
      create_song(display_artist: with_circle)
      Circle.create!(name: '設定済み').display_artists << with_circle

      get admin_display_artists_path, headers: RESULTS_FRAME
      assert_select 'button[aria-pressed="false"][data-admin-chip="サークル未設定"]', text: /1/
      assert_select 'button[aria-pressed="false"][data-admin-chip="読みなし"]'

      get admin_display_artists_path(filters: { circle_setup: 'missing' }), headers: RESULTS_FRAME
      assert_select 'button[aria-pressed="true"][data-admin-chip="サークル未設定"]'
      assert_select 'a.row-link', text: 'サークルなし'
      assert_select 'a.row-link', text: 'サークルあり', count: 0

      get admin_display_artists_path(filters: { name_reading: 'blank' }), headers: RESULTS_FRAME
      assert_select 'button[aria-pressed="true"][data-admin-chip="読みなし"]'
      assert_select 'a.row-link', text: 'サークルなし'
    end

    test 'the orphan condition lists artists without songs' do
      create_song(display_artist: create_display_artist(name: '曲あり'))
      create_display_artist(name: '孤立')

      get admin_display_artists_path(filters: { songs: 'blank' }), headers: RESULTS_FRAME

      assert_select 'a.row-link', text: '孤立'
      assert_select 'a.row-link', text: '曲あり', count: 0
      # ホームの「孤立アーティスト」と同じ名前のチップが押された状態になる
      assert_select 'button[aria-pressed="true"][data-admin-chip="孤立アーティスト"]'
    end

    test 'a search matches the name and the reading' do
      create_display_artist(name: '東方の人', name_reading: 'とうほう')
      create_display_artist(name: '別の人', name_reading: 'べつ')

      get admin_display_artists_path(q: 'とうほう'), headers: RESULTS_FRAME

      assert_select 'a.row-link', count: 1, text: '東方の人'
      assert_select '[data-admin-list-count="1"]'
    end

    test 'sortable headers are the name and the added date only' do
      create_display_artist

      get admin_display_artists_path(sort: 'name', direction: 'asc'), headers: RESULTS_FRAME

      assert_select 'th[scope="col"][aria-sort="ascending"] button[data-admin-sort="name"]'
      assert_select 'button[data-admin-sort="created_at"]'
      assert_select 'button[data-admin-sort]', 2
    end

    # --- 詳細・編集 ---

    test 'the detail page shows the heading, circles and the song link' do
      artist = create_display_artist(name: '詳細のアーティスト', name_reading: 'しょうさい', url: 'https://example.com/artists/detail')
      circle = Circle.create!(name: '詳細サークル')
      circle.display_artists << artist
      Prosopite.pause { 2.times { |index| create_song(display_artist: artist, title: "詳細の曲 #{index}") } }
      get admin_display_artists_path(q: '詳細')

      get admin_display_artist_path(artist)

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'h1', text: '詳細のアーティスト'
      assert_select 'a[href="https://example.com/artists/detail"][rel="noopener"]'
      assert_select '[data-admin-detail-circles="1"] a', text: '詳細サークル'
      # サークルは名前を打つ欄ではなく、候補から選ぶピッカー。付いているアーティストでは「サークルを変更」で開く
      assert_select '[data-admin-circles-form]:not([open]) summary', text: 'サークルを変更'
      assert_select 'form[action=?][data-controller="circle-picker"][data-circle-picker-options-url-value=?]', circles_admin_display_artist_path(artist), options_admin_circles_path do
        assert_select 'input[type="hidden"][name="circles[ids][]"][value=""]', 1
        assert_select '[data-circle-picker-chip][data-name="詳細サークル"] input[type="hidden"][name="circles[ids][]"][value=?]', circle.id
        assert_select '[data-circle-picker-chip] button[aria-label="詳細サークルを外す"]'
        assert_select 'label[for="admin-circle-search"]'
        assert_select 'input#admin-circle-search[role="combobox"][aria-controls="admin-circle-options"][aria-expanded="false"]'
        assert_select 'ul#admin-circle-options[role="listbox"][hidden]'
        assert_select 'input[name="circles"]', 0
      end
      assert_select '[data-admin-detail-songs="2"]' do
        assert_select 'a[href=?]', admin_songs_path(filters: { display_artist_id: artist.id }), text: /配信曲で見る/
        assert_select 'li', 2
      end
      assert_select 'nav[aria-label="現在地"] a[href=?]', admin_display_artists_path(q: '詳細', anchor: "record-#{artist.id}")
      assert_select 'a[href=?]', edit_admin_display_artist_path(artist)
    end

    test 'the page title and breadcrumb name the kind as short as the song pages do' do
      artist = create_display_artist(karaoke_type: 'JOYSOUND(うたスキ)', name: '種別のアーティスト')

      get edit_admin_display_artist_path(artist)

      assert_select 'title', text: /\A\[うたスキ\] 種別のアーティストを編集/
      assert_select 'nav[aria-label="現在地"] a[href=?]', admin_display_artist_path(artist), text: '[うたスキ] 種別のアーティスト'
    end

    test 'the detail page marks an artist without circles or songs' do
      artist = create_display_artist

      get admin_display_artist_path(artist)

      assert_select '[data-admin-detail-circles="0"] [data-admin-status="partial"]', text: /未設定/
      # 未設定なら開閉のボタンを出さず、フォームをそのまま出す。検索語が空のときのために、アーティスト名を near で渡す
      assert_select 'details[data-admin-circles-form], [data-admin-circles-form] summary', 0
      assert_select 'div[data-admin-circles-form] form[data-circle-picker-near-value=?]', artist.name do
        assert_select '[data-circle-picker-target="chips"] [data-circle-picker-chip]', 0
      end
      assert_select '[data-admin-detail-songs="0"] a', 0
    end

    test 'the edit page opens on the new layout and saves the reading and URL' do
      artist = create_display_artist

      get edit_admin_display_artist_path(artist)
      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'input[name="display_artist[name_reading]"]'

      patch admin_display_artist_path(artist), params: { display_artist: { name_reading: 'よみ' } }
      assert_redirected_to admin_display_artist_path(artist)
      assert_equal 'よみ', artist.reload.name_reading
    end

    test 'the operation page opens on the new layout' do
      get operation_admin_display_artists_path(operation: 'fetch_dam_artist')

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
    end

    # --- 操作（外部サイトには触らない） ---

    test 'the orphan cleanup page offers the dry run and the TSV output, both on by default' do
      orphan = create_display_artist(name: '曲のないアーティスト')
      create_song(display_artist: create_display_artist(name: '曲のあるアーティスト'))

      get operation_admin_display_artists_path(operation: 'cleanup_orphan_display_artists')

      assert_response :success
      assert_select 'h1', text: '孤立アーティストを削除'
      # 消す前に、ホームの「孤立アーティスト」と同じ件数と、その一覧への道を出す
      count = DisplayArtist.where.missing(:songs).count
      assert_includes DisplayArtist.where.missing(:songs), orphan
      assert_select "[data-admin-operation-metric=\"#{count}\"]", text: /対象：孤立アーティスト（#{count}件）/ do
        assert_select 'a[href=?]', admin_display_artists_path(filters: { songs: 'blank' }), text: '一覧で見る'
      end
      assert_select 'input[type="checkbox"][name="operation_fields[dry_run]"][checked="checked"]'
      assert_select 'input[type="checkbox"][name="operation_fields[export_tsv]"][checked="checked"]'
      assert_select 'label', text: /削除せず対象を確認する/
      assert_select 'label', text: /削除したアーティストをTSVで出力する/
    end

    # ファイルを受け取る操作はフォームの Turbo を切るので、確認は confirm-submit が出す（付いていないと確認なしで削除が走る）。
    # 1 テストで同じページを何度も開くと、別々のリクエストの同じ問い合わせが N+1 と判定されるので、操作ごとに分ける
    # 値は [確認の見出し, 「プレビューのみ」のチェックの数]
    { 'validate_display_artist_urls' => ['アーティストURLを検証します。実行しますか？', 0],
      'cleanup_invalid_display_artists' => ['URLが無効なアーティストを削除します。実行しますか？', 1],
      'cleanup_orphan_display_artists' => ['楽曲が紐づいていないアーティストを削除します。実行しますか？', 1] }.each do |operation, (message, previews)|
      test "the #{operation} operation returns a file and still asks before running" do
        get operation_admin_display_artists_path(operation:)

        assert_response :success
        assert_select 'form[data-turbo="false"][data-controller="confirm-submit"]', 1
        assert_confirmation_prompt 'button[type="submit"]', message
        # 「プレビューのみ」が付いた操作は、チェックがあるときの見出しと本文をチェックに持たせる
        assert_select 'input[type="checkbox"][name="operation_fields[dry_run]"][checked][data-admin-confirm-preview^=?]', 'プレビューだけを実行します（削除せず', previews
        assert_select 'input[type="checkbox"][name="operation_fields[dry_run]"][data-admin-confirm-preview-detail=?]', 'DBは変更しません。', previews
        # 「プレビューのみ」を外すと消す操作は、結果がファイルでも「書き出す」と呼ばない
        assert_select 'button[type="submit"]', text: previews.positive? ? /実行する/ : /書き出す/
      end
    end

    test 'the orphan cleanup can skip the TSV output' do
      create_display_artist(name: 'TSV なしの孤立')

      assert_difference -> { DisplayArtist.count }, -1 do
        post operation_admin_display_artists_path(operation: 'cleanup_orphan_display_artists'), params: { operation_fields: { dry_run: '0', export_tsv: '0' } }
      end

      follow_redirect!
      assert_select '[data-admin-flash="notice"]', text: /TSVは出力していません/
    end

    # --- 一覧で選んで、サークルをまとめて付ける ---

    test 'the list has a checkbox on every row, also in the rows read on' do
      artist = create_display_artist(name: '選べるアーティスト')

      get admin_display_artists_path

      assert_select 'th.select-cell input[aria-label="表示中の行をすべて選ぶ"]', 1
      assert_select "tr[data-admin-record='#{artist.id}'] input[type='checkbox'][name='record_ids[]'][form='admin-bulk'][value='#{artist.id}']:not([checked])", 1
      assert_select "form#admin-bulk[action='#{bulk_circles_admin_display_artists_path}'][method='post']", 1
      # 1 件も選んでいない間は、バーを出さない
      assert_select '.selection-bar[hidden]', 1

      get admin_display_artists_path, headers: { ResourcesController::CONTINUATION_HEADER => 'true' }
      assert_select "input[name='record_ids[]'][value='#{artist.id}']", 1
    end

    test 'lists without a bulk action have no checkboxes' do
      Circle.create!(name: '選べないサークル')

      get admin_circles_path

      assert_select '.select-cell, .selection-bar, #admin-bulk', 0
    end

    test 'the chosen artists get the circles, and the list is refreshed in place' do
      chosen = [create_display_artist, create_display_artist]
      other = create_display_artist
      circle = Circle.create!(name: '前からのサークル')
      chosen.last.circles << circle

      post bulk_circles_admin_display_artists_path, params: { record_ids: chosen.map(&:id), circles: { ids: [circle.id] } }, as: :turbo_stream

      assert_response :success
      assert_select 'turbo-stream[action="refresh"][method="morph"][scroll="preserve"]', 1
      assert_select '[data-toasts-message]', text: '1件のアーティストに「前からのサークル」を付けました。1件は、もう付いていたので、そのままです。'
      assert_equal chosen.map(&:id).sort, circle.display_artists.ids.sort
      assert_empty other.reload.circles
    end

    test 'a refused bulk change tells why in the dialog' do
      artist = create_display_artist

      assert_no_difference -> { DisplayArtistsCircle.count } do
        post bulk_circles_admin_display_artists_path, params: { record_ids: [artist.id] }, as: :turbo_stream
      end

      assert_response :unprocessable_content
      assert_select 'turbo-stream[action="update"][target="admin-bulk-error"]', text: /付けるサークルを、候補から選んでください。/
    end

    test 'a bulk change that changes nothing says so' do
      artist = create_display_artist
      artist.circles << (circle = Circle.create!(name: '前からのサークル'))

      assert_no_difference [-> { DisplayArtistsCircle.count }, -> { ChangeLog.count }] do
        post bulk_circles_admin_display_artists_path, params: { record_ids: [artist.id], circles: { ids: [circle.id] } }, as: :turbo_stream
      end

      assert_select '[data-toasts-message]', text: '変更はありませんでした。選んだ1件には、もう「前からのサークル」が付いています。'
    end

    test 'a bulk change with circles in a wrong shape is refused, not an error' do
      artist = create_display_artist

      ['x', ['x']].each do |circles|
        Prosopite.pause { post bulk_circles_admin_display_artists_path, params: { record_ids: [artist.id], circles: } }
        assert_response :unprocessable_content
      end
      assert_empty artist.reload.circles
    end

    test 'a bulk change is denied when the policy refuses the update' do
      artist = create_display_artist
      circle = Circle.create!(name: '付けられないサークル')

      with_denied_policy(DisplayArtistPolicy, :update?) do
        assert_no_difference [-> { DisplayArtistsCircle.count }, -> { ChangeLog.count }] do
          post bulk_circles_admin_display_artists_path, params: { record_ids: [artist.id], circles: { ids: [circle.id] } }, as: :turbo_stream
        end
      end
      assert_redirected_to admin_root_path
    end

    test 'a bulk change does not create a circle when the circle policy refuses to' do
      artist = create_display_artist

      with_denied_policy(CirclePolicy, :create?) do
        assert_no_difference [-> { Circle.count }, -> { DisplayArtistsCircle.count }] do
          post bulk_circles_admin_display_artists_path, params: { record_ids: [artist.id], circles: { new_names: ['作れないサークル'] } }, as: :turbo_stream
        end
      end
      assert_redirected_to admin_root_path
    end

    test 'the leading-name circle page lists every candidate checked, for any registered circle' do
      lost_word = create_display_artist(name: '東方LostWord feat.ランコ', karaoke_type: 'JOYSOUND')
      buta = create_display_artist(name: '豚乙女 × ランコ')
      linked = create_display_artist(name: '豚乙女')
      create_display_artist(name: '登録のないサークル feat.ランコ')
      Circle.create!(name: '東方LostWord')
      linked.circles << Circle.create!(name: '豚乙女')

      get operation_admin_display_artists_path(operation: 'link_leading_name_circles')

      assert_response :success
      assert_equal LeadingNameCircle.candidates.map(&:id).sort, css_select('input[name="target_ids[]"][checked]').pluck('value').sort
      assert_select "tr[data-admin-target=\"#{lost_word.id}\"]", text: /東方LostWord feat\.ランコ.*東方LostWord/m
      assert_select "tr[data-admin-target=\"#{buta.id}\"]", text: /豚乙女 × ランコ.*豚乙女/m
      assert_select 'button[type="submit"]', text: /実行する（2件）/
      assert_select 'form.checklist [data-turbo-confirm], input[name="operation_fields[dry_run]"]', 0
      # 表に出ない残りは、サークルを足すか、一覧で選んで付ける
      assert_select 'a[data-admin-new-link][href=?]', new_admin_circle_path, text: /サークルを追加/
      assert_select '[data-admin-targets-rest="1"] a[href=?]', admin_display_artists_path(filters: { circles: 'blank' }), text: '1件'
    end

    test 'the leading-name circle operation links only the checked artists, keeps the log and returns to the list' do
      checked, unchecked, changed = %w[ランコ めらみぽっぷ いずみん].map { |singer| create_display_artist(name: "豚乙女 feat.#{singer}") }
      other = create_display_artist(name: '豚乙女なんとか')
      circle = Circle.create!(name: '豚乙女')
      manual = Circle.create!(name: '手で選んだサークル')
      get admin_display_artists_path(q: '豚乙女')
      # ページを開いたあとに、手でサークルを付けた
      changed.circles << manual

      # 対象でないアーティストの ID が来ても、付けない。名前からサークルを作ることもない
      assert_no_difference -> { Circle.count } do
        post operation_admin_display_artists_path(operation: 'link_leading_name_circles'),
             params: { target_ids: [checked, changed, other].map { |artist| "#{artist.id}:#{circle.id}" } }
      end

      assert_redirected_to admin_display_artists_path(q: '豚乙女')
      follow_redirect!
      assert_select '[data-admin-flash="notice"]', text: '1件のアーティストにサークルを紐づけました。2件は、ページを開いたあとに対象や付けるサークルが変わったので、変えていません。'
      assert_equal [checked], circle.display_artists.to_a
      assert_empty unchecked.reload.circles
      assert_equal [manual], changed.reload.circles.to_a
      assert_equal [[checked.id, 'Anonymous user']], ChangeLog.where(resource_key: 'display_artist').pluck(:record_id, :actor_name)
    end

    # 画面で確かめたサークルだけを付ける
    test 'the leading-name circle operation never links a circle other than the one shown' do
      artist = create_display_artist(name: '豚乙女 × 幽閉サテライト feat.ランコ')
      Circle.create!(name: '豚乙女')
      get operation_admin_display_artists_path(operation: 'link_leading_name_circles')
      shown = css_select('input[name="target_ids[]"]').pluck('value')
      # ページを開いたあとに、もっと長く一致するサークルができた
      Circle.create!(name: '豚乙女×幽閉サテライト')

      assert_no_difference [-> { DisplayArtistsCircle.count }, -> { ChangeLog.count }] do
        post operation_admin_display_artists_path(operation: 'link_leading_name_circles'), params: { target_ids: shown }
      end

      follow_redirect!
      assert_select '[data-admin-flash="notice"]', text: '変更はありませんでした。1件は、ページを開いたあとに対象や付けるサークルが変わったので、変えていません。'
      assert_empty artist.reload.circles
    end

    test 'the leading-name circle operation links nothing when nothing is checked' do
      create_display_artist(name: '豚乙女 feat.ランコ')
      Circle.create!(name: '豚乙女')

      assert_no_difference -> { DisplayArtistsCircle.count } do
        post operation_admin_display_artists_path(operation: 'link_leading_name_circles')
      end

      follow_redirect!
      assert_select '[data-admin-flash="alert"]', text: /アーティストが選ばれていません。/
    end

    test 'the leading-name circle page says so when there is no candidate' do
      create_display_artist(name: '登録のないサークル feat.ランコ')

      get operation_admin_display_artists_path(operation: 'link_leading_name_circles')

      assert_select '[data-admin-empty]', text: 'いま対象になるものはありません。'
      assert_select 'form.checklist', 0
    end

    test 'the DAM reading operation hands off to the DAM artist URL fetcher and returns to its page with the progress' do
      progress_id = SecureRandom.uuid
      called = false
      original_fetch = DamArtistUrl.method(:fill_dam_artist_readings)
      DamArtistUrl.define_singleton_method(:fill_dam_artist_readings) do |progress: nil|
        called = true
        progress.call(percentage: 55, status: '外部サイト取得中', label: 'DAMアーティスト読みを取得しています')
      end

      begin
        perform_enqueued_jobs do
          post operation_admin_display_artists_path(operation: 'fetch_dam_artist'), params: { operation_progress_id: progress_id }
        end
      ensure
        DamArtistUrl.define_singleton_method(:fill_dam_artist_readings, &original_fetch)
      end

      assert called
      assert_response :see_other
      assert_redirected_to operation_admin_display_artists_path(operation: 'fetch_dam_artist', operation_progress_id: progress_id)
      progress = OperationProgress.read(progress_id)
      assert_equal 'completed', progress[:state]
      assert_equal 100, progress[:percentage]
    end

    # --- 削除 ---

    test 'only an artist without songs offers a delete that names it, and deleting returns to the list' do
      orphan = create_display_artist(name: '削除するアーティスト')
      with_songs = create_display_artist(name: '曲のあるアーティスト')
      create_song(display_artist: with_songs)

      get admin_display_artist_path(with_songs)
      assert_select 'form[data-admin-delete-confirmation]', 0

      get admin_display_artist_path(orphan)
      assert_confirmation_prompt "form[action='#{admin_display_artist_path(orphan)}']",
                                 'アーティスト「[DAM] 削除するアーティスト」を削除します。この操作は取り消せません。削除してよろしいですか？'

      assert_difference -> { DisplayArtist.count }, -1 do
        delete admin_display_artist_path(orphan)
      end
      assert_response :see_other
      assert_redirected_to admin_display_artists_path
    end

    # --- サークルの付け替え（登録済みは ID、その場で足す新しいサークルは名前） ---

    test 'circles action replaces the circles by id and logs the change' do
      artist = create_display_artist
      Circle.create!(name: '古いサークル').display_artists << artist
      new_circle = Circle.create!(name: '新しいサークル')
      other_circle = Circle.create!(name: '別のサークル')

      assert_difference -> { Admin::ChangeLog.count }, 1 do
        patch circles_admin_display_artist_path(artist), params: { circles: { ids: ['', new_circle.id, other_circle.id] } }
      end

      assert_redirected_to admin_display_artist_path(artist)
      follow_redirect!
      assert_select '[data-admin-flash="notice"]', text: 'サークルを更新しました。'
      assert_equal [new_circle, other_circle], artist.reload.circles.to_a
      log = Admin::ChangeLog.recent_first.first
      assert_equal 'display_artist', log.resource_key
      assert_equal '古いサークル', log.changed_fields['circles']['before']
      assert_equal '新しいサークル/別のサークル', log.changed_fields['circles']['after']
    end

    test 'circles action creates a new circle on save and names it in the notice' do
      artist = create_display_artist
      existing = Circle.create!(name: '登録済みのサークル')

      assert_difference -> { Circle.count }, 1 do
        patch circles_admin_display_artist_path(artist), params: { circles: { ids: ['', existing.id], new_names: [' その場のサークル '] } }
      end

      follow_redirect!
      assert_select '[data-admin-flash="notice"]', text: 'サークルを更新しました（新しく作ったサークル：その場のサークル）。'
      assert_equal %w[登録済みのサークル その場のサークル], artist.reload.circles.map(&:name)
      assert_equal 'create', Admin::ChangeLog.find_by!(resource_key: 'circle').event
    end

    test 'circles action refuses a new name that already exists under another spelling' do
      artist = create_display_artist
      Circle.create!(name: 'YEKproject')

      assert_no_difference [-> { Circle.count }, -> { Admin::ChangeLog.count }] do
        patch circles_admin_display_artist_path(artist), params: { circles: { ids: [''], new_names: ['ＹＥＫ Project'] } }
      end

      follow_redirect!
      assert_select '[data-admin-flash="alert"]', text: /「ＹＥＫ Project」は、もうある「YEKproject」と同じ名前です/
      assert_empty artist.reload.circles
    end

    test 'circles action with an unknown id changes nothing' do
      artist = create_display_artist
      circle = Circle.create!(name: '既存サークル')
      circle.display_artists << artist

      assert_no_difference -> { Admin::ChangeLog.count } do
        patch circles_admin_display_artist_path(artist), params: { circles: { ids: [circle.id, SecureRandom.uuid] } }
      end

      follow_redirect!
      assert_select '[data-admin-flash="alert"]', text: /選んだサークルが見つかりません/
      assert_equal [circle], artist.reload.circles.to_a
    end

    test 'circles action with only the blank id removes every circle' do
      artist = create_display_artist
      Circle.create!(name: '外すサークル').display_artists << artist

      patch circles_admin_display_artist_path(artist), params: { circles: { ids: [''] } }

      assert_redirected_to admin_display_artist_path(artist)
      assert_empty artist.reload.circles
      assert_equal 1, Admin::ChangeLog.where(resource_key: 'display_artist').count
    end

    # circles が来ない壊れた要求で、全部外してしまわない
    test 'circles action without the circles key is a bad request and keeps the circles' do
      artist = create_display_artist
      Circle.create!(name: '残るサークル').display_artists << artist

      patch circles_admin_display_artist_path(artist), params: { other: 'x' }

      assert_response :bad_request
      assert_equal 1, artist.reload.circles.count
    end

    # 新しい名前だけの要求で、今のサークルを全部外さない（フォームは番兵で ids を必ず送る）
    test 'circles action without ids is a bad request and keeps the circles' do
      artist = create_display_artist
      Circle.create!(name: '残るサークル').display_artists << artist

      assert_no_difference -> { Circle.count } do
        patch circles_admin_display_artist_path(artist), params: { circles: { new_names: ['新しい名前だけ'] } }
      end

      assert_response :bad_request
      assert_equal ['残るサークル'], artist.reload.circles.map(&:name)
    end

    test 'circles action with the same circles says nothing changed and logs nothing' do
      artist = create_display_artist
      circle = Circle.create!(name: '同じサークル')
      circle.display_artists << artist

      assert_no_difference -> { Admin::ChangeLog.count } do
        patch circles_admin_display_artist_path(artist), params: { circles: { ids: ['', circle.id] } }
      end

      follow_redirect!
      assert_select '[data-admin-flash="notice"]', text: '変更はありませんでした。'
    end

    test 'circles action does not create a circle when the circle policy refuses to' do
      artist = create_display_artist
      CirclePolicy.alias_method :original_create?, :create?
      CirclePolicy.define_method(:create?) { false }

      begin
        assert_no_difference -> { Circle.count } do
          patch circles_admin_display_artist_path(artist), params: { circles: { ids: [''], new_names: ['作れないサークル'] } }
        end
        assert_redirected_to admin_root_path
      ensure
        CirclePolicy.alias_method :create?, :original_create?
        CirclePolicy.remove_method :original_create?
      end
    end

    test 'circles action is denied when the policy refuses the update' do
      artist = create_display_artist
      Circle.create!(name: '守るサークル').display_artists << artist
      DisplayArtistPolicy.alias_method :original_update?, :update?
      DisplayArtistPolicy.define_method(:update?) { false }

      begin
        assert_no_difference -> { Admin::ChangeLog.count } do
          patch circles_admin_display_artist_path(artist), params: { circles: { ids: [''] } }
        end
        assert_redirected_to admin_root_path
        assert_equal 1, artist.reload.circles.count

        get admin_display_artist_path(artist)
        assert_select 'form[action=?]', circles_admin_display_artist_path(artist), 0
      ensure
        DisplayArtistPolicy.alias_method :update?, :original_update?
        DisplayArtistPolicy.remove_method :original_update?
      end
    end

    private

    def with_denied_policy(policy, query)
      original = policy.instance_method(query)
      policy.define_method(query) { false }
      yield
    ensure
      policy.define_method(query, original)
    end
  end
end
