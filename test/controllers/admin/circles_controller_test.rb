require 'test_helper'

module Admin
  class CirclesControllerTest < ActionDispatch::IntegrationTest
    RESULTS_FRAME = { 'Turbo-Frame' => 'admin-results' }.freeze

    # --- 一覧 ---

    test 'the list is on the new layout with its own search bar and a results frame' do
      Circle.create!(name: '一覧のサークル')

      get admin_circles_path

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'input[type="search"][placeholder=?]', 'サークル名'
      assert_select 'turbo-frame#admin-results[target="_top"]' do
        assert_select 'table caption', text: /サークルの一覧/
        assert_select 'a.row-link', text: '一覧のサークル'
      end
      assert_select 'nav[aria-label="現在地"] ol li[aria-current="page"]', text: 'サークル'
    end

    test 'a results frame request renders only the frame' do
      Circle.create!(name: '枠だけ')

      get admin_circles_path(q: '枠だけ'), headers: RESULTS_FRAME

      assert_response :success
      assert_select '.app-sidebar, .app-header, form#admin-search', 0
      assert_select 'a.row-link', text: '枠だけ'
    end

    test 'the list stays within its query budget' do
      Prosopite.pause do
        3.times do |index|
          circle = Circle.create!(name: "予算 #{index}")
          artist = create_display_artist
          circle.display_artists << artist
          create_song(display_artist: artist)
        end
      end

      assert_admin_list_query_budget(admin_circles_path, frame_path: admin_circles_path(q: '予算'))
    end

    test 'a row shows two artists with the rest as +N, and the song count' do
      circle = Circle.create!(name: '列のサークル')
      %w[一人目 二人目 三人目 四人目].each_with_index do |name, index|
        DisplayArtistsCircle.create!(display_artist: create_display_artist(name:), circle:, created_at: (10 - index).days.ago)
      end
      Prosopite.pause { 2.times { create_song(display_artist: circle.display_artists.first) } }

      get admin_circles_path, headers: RESULTS_FRAME

      assert_select "tr[data-admin-record='#{circle.id}']" do
        assert_select 'a.row-link', text: '列のサークル'
        assert_select '[data-admin-artists="4"]' do
          assert_select 'span.truncate', 2
          # 名前と名前は「、」で区切る（空白だけだと 1 つの名前に見える）。最後の名前のあとには付けない
          assert_select 'span.truncate', text: '一人目、'
          assert_select 'span.truncate', text: '二人目'
          assert_select '[data-admin-more-count="2"] .sr-only', text: 'ほか2人'
        end
        assert_select 'td', text: '2'
      end
    end

    test 'a row without artists says so and shows zero songs' do
      circle = Circle.create!(name: '空の行')

      get admin_circles_path, headers: RESULTS_FRAME

      assert_select "tr[data-admin-record='#{circle.id}'] [data-admin-artists='0']", text: 'なし'
    end

    test 'the song count adds the songs of every artist of the circle once' do
      circle = Circle.create!(name: '曲数のサークル')
      first = create_display_artist
      second = create_display_artist
      circle.display_artists << first
      circle.display_artists << second
      Prosopite.pause do
        3.times { create_song(display_artist: first) }
        2.times { create_song(display_artist: second) }
      end

      get admin_circles_path(q: '曲数のサークル'), headers: RESULTS_FRAME

      assert_select "tr[data-admin-record='#{circle.id}'] td .tabular-nums", text: '5'
    end

    test 'the empty-circle chip counts and toggles' do
      Circle.create!(name: '空のサークル甲')
      Circle.create!(name: '空のサークル乙')
      used = Circle.create!(name: '使われているサークル')
      used.display_artists << create_display_artist

      get admin_circles_path, headers: RESULTS_FRAME
      assert_select 'button[aria-pressed="false"][data-admin-chip="空のサークル"]', text: /2/

      get admin_circles_path(filters: { deletion_candidate: 'only' }), headers: RESULTS_FRAME
      assert_select 'button[aria-pressed="true"][data-admin-chip="空のサークル"]'
      assert_select 'a.row-link', text: '空のサークル甲'
      assert_select 'a.row-link', text: '使われているサークル', count: 0
    end

    # 曲はアーティストを通して数えるので、曲のないアーティストがいても、ほかのアーティストに曲があれば「曲なし」に入れない。
    # 曲のないアーティストが 2 人いても、行は 1 つ
    test 'the songs blank condition lists only circles without any song, once each' do
      mixed = Circle.create!(name: '曲のあるサークル')
      mixed.display_artists << create_display_artist << create_display_artist
      create_song(display_artist: mixed.display_artists.first)
      silent = Circle.create!(name: '曲のないサークル')
      silent.display_artists << create_display_artist << create_display_artist

      get admin_circles_path(filters: { songs: 'blank' }), headers: RESULTS_FRAME

      assert_equal(['曲のないサークル'], css_select('a.row-link').map { |link| link.text.strip })
      assert_select '[data-admin-list-count="1"]'
    end

    test 'a search matches the name' do
      Circle.create!(name: '上海アリス')
      Circle.create!(name: '別のサークル')

      get admin_circles_path(q: 'アリス'), headers: RESULTS_FRAME

      assert_select 'a.row-link', count: 1, text: '上海アリス'
      assert_select '[data-admin-list-count="1"]'
    end

    test 'the list is ordered by name and only the name header sorts' do
      Circle.create!(name: 'ろ')
      Circle.create!(name: 'あ')
      Circle.create!(name: 'い')

      get admin_circles_path, headers: RESULTS_FRAME

      names = css_select('a.row-link').map { |link| link.text.strip }
      assert_equal %w[あ い ろ], names
      assert_select 'button[data-admin-sort]', 1
      assert_select 'button[data-admin-sort="name"]'
    end

    # --- 詳細・編集 ---

    test 'the detail page shows the heading, artists with kind badges and the song count' do
      circle = Circle.create!(name: '詳細のサークル')
      artist = create_display_artist(name: '詳細のアーティスト')
      circle.display_artists << artist
      Prosopite.pause { 2.times { create_song(display_artist: artist) } }

      get admin_circle_path(circle)

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'h1', text: '詳細のサークル'
      assert_select '[data-admin-detail-artists="1"]' do
        assert_select 'a[href=?]', admin_display_artist_path(artist), text: '詳細のアーティスト'
        assert_select '[data-admin-kind="dam"]'
      end
      # 数字と単位の間は空けない（admin_count の決まり）
      assert_select '[data-admin-detail-songs="2"] p', text: '2曲'
      assert_select '[data-admin-circle-empty]', 0
      assert_select 'a[href=?]', edit_admin_circle_path(circle)
      assert_select 'form[data-admin-delete-confirmation]', 0
    end

    test 'the detail page keeps artists in the order they were linked' do
      circle = Circle.create!(name: '並びのサークル')
      DisplayArtistsCircle.create!(display_artist: create_display_artist(name: 'ZZZ 先'), circle:, created_at: 2.days.ago)
      DisplayArtistsCircle.create!(display_artist: create_display_artist(name: 'AAA 後'), circle:, created_at: 1.day.ago)

      get admin_circle_path(circle)

      assert_equal ['ZZZ 先', 'AAA 後'], css_select('[data-admin-detail-artists] li a').map(&:text)
    end

    test 'the detail page marks an empty circle in one line' do
      circle = Circle.create!(name: '空のサークル')

      get admin_circle_path(circle)

      assert_select '[data-admin-circle-empty]', 1
      assert_select '[data-admin-detail-artists="0"]', text: /なし/
    end

    test 'the edit page opens on the new layout and renames the circle' do
      circle = Circle.create!(name: '改名前')

      get edit_admin_circle_path(circle)
      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'input[name="circle[name]"]'

      patch admin_circle_path(circle), params: { circle: { name: '改名後' } }
      assert_redirected_to admin_circle_path(circle)
      assert_equal '改名後', circle.reload.name
    end

    # --- 追加 ---

    test 'the list offers adding a circle, and the new page creates one' do
      get admin_circles_path
      assert_select 'a[data-admin-new-link][href=?]', new_admin_circle_path, text: /追加/

      get new_admin_circle_path
      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'h1', text: 'サークルを追加'
      # 一覧のボタン・見出しと同じく「追加」と呼ぶ（「作成」と混ぜない）
      assert_select 'button[type="submit"]', text: '追加'

      assert_difference -> { Circle.count }, 1 do
        post admin_circles_path, params: { circle: { name: '新しいサークル' } }
      end
      assert_redirected_to admin_circle_path(Circle.find_by!(name: '新しいサークル'))
      assert_equal 'サークルを追加しました。', flash[:notice]
    end

    test 'a duplicate name is refused with the error summary on the new page' do
      Circle.create!(name: '重複するサークル')

      assert_no_difference -> { Circle.count } do
        post admin_circles_path, params: { circle: { name: '重複するサークル' } }
      end

      assert_response :unprocessable_content
      assert_select '[data-admin-form-error-summary]', text: /すでに存在します|has already been taken/
      assert_select 'input[name="circle[name]"][aria-invalid="true"]'
    end

    test 'the new page refuses a name that only differs in width or case' do
      Circle.create!(name: 'IOSYS')

      assert_no_difference -> { Circle.count } do
        post admin_circles_path, params: { circle: { name: 'ｉｏｓｙｓ' } }
      end

      assert_response :unprocessable_content
      assert_select '[data-admin-form-error-summary]', text: /もうある「IOSYS」と同じ名前です/
    end

    # --- 削除 ---

    test 'only an empty circle offers a delete that names it, and deleting returns to the list' do
      empty = Circle.create!(name: '削除するサークル')
      used = Circle.create!(name: '使われているサークル')
      used.display_artists << create_display_artist

      get admin_circle_path(used)
      assert_select 'form[data-admin-delete-confirmation]', 0

      get admin_circle_path(empty)
      assert_confirmation_prompt "form[action='#{admin_circle_path(empty)}']",
                                 'サークル「削除するサークル」を削除します。この操作は取り消せません。削除してよろしいですか？'
      # 確認の実行ボタンは「実行する」ではなく、動詞をそのまま出す
      assert_select "form[action='#{admin_circle_path(empty)}'][data-admin-confirm-label='削除する']"

      assert_difference -> { Circle.count }, -1 do
        delete admin_circle_path(empty)
      end
      assert_response :see_other
      assert_redirected_to admin_circles_path
    end

    # --- 操作：空のサークルを削除 ---

    test 'the list offers the empty circle cleanup, which shows the count and previews by default' do
      Circle.create!(name: '空のサークル丙')
      Circle.create!(name: '使われているサークル').display_artists << create_display_artist

      get admin_circles_path
      assert_select 'a[href=?]', operation_admin_circles_path(operation: 'cleanup_empty_circles'), text: /空のサークルを削除/

      get operation_admin_circles_path(operation: 'cleanup_empty_circles')

      assert_response :success
      assert_select 'h1', text: '空のサークルを削除'
      assert_select 'p', text: /アーティストも曲も紐づいていないサークル（空のサークル）を削除します/
      # 消す前に、ホームの「空のサークル」と同じ件数と、その一覧への道を出す
      assert_select '[data-admin-operation-metric="1"]', text: /対象：空のサークル（1件）/ do
        assert_select 'a[href=?]', admin_circles_path(filters: { deletion_candidate: 'only' }), text: '一覧で見る'
      end
      assert_select 'form[data-turbo="false"][data-controller="confirm-submit"]', 1
      assert_confirmation_prompt 'button[type="submit"]', 'アーティストも曲も紐づいていないサークルを削除します。実行しますか？'
      assert_select 'input[type="checkbox"][name="operation_fields[dry_run]"][checked="checked"]'
      assert_select 'input[type="checkbox"][name="operation_fields[export_tsv]"][checked="checked"]'
      assert_select 'label', text: /削除したサークルをTSVで出力する/
    end

    test 'the empty circle cleanup previews the TSV without deleting' do
      empty = Circle.create!(name: 'プレビューの空のサークル')

      assert_no_difference -> { Circle.count } do
        post operation_admin_circles_path(operation: 'cleanup_empty_circles'), params: { operation_fields: { dry_run: '1', export_tsv: '1' } }
      end

      assert_response :success
      assert_includes response.headers['Content-Disposition'], 'preview_deleted_empty_circles.tsv'
      assert_includes response.body, "id\tname"
      assert_includes response.body, "#{empty.id}\tプレビューの空のサークル"
    end

    test 'the empty circle cleanup deletes only circles without artists or songs' do
      Circle.create!(name: '消える空のサークル')
      used = Circle.create!(name: '残るサークル')
      used.display_artists << create_display_artist

      assert_difference -> { Circle.count }, -1 do
        post operation_admin_circles_path(operation: 'cleanup_empty_circles'), params: { operation_fields: { dry_run: '0', export_tsv: '0' } }
      end

      assert Circle.exists?(used.id)
      follow_redirect!
      assert_select '[data-admin-flash="notice"]', text: '空のサークルを削除しました。削除件数: 1件。TSVは出力していません。'
    end

    test 'the empty circle cleanup says so when nothing is empty' do
      Circle.create!(name: '使われているサークル').display_artists << create_display_artist

      post operation_admin_circles_path(operation: 'cleanup_empty_circles'), params: { operation_fields: { dry_run: '0', export_tsv: '1' } }

      follow_redirect!
      assert_select '[data-admin-flash="notice"]', text: '削除対象のレコードはありませんでした。'
    end

    # --- アーティストの詳細のサークルピッカーの候補 ---

    test 'options returns matching circles with artist counts, and a new option for an unknown name' do
      circle = Circle.create!(name: '岸田教団&THE明星ロケッツ')
      circle.display_artists << create_display_artist

      get options_admin_circles_path(q: '岸田')

      assert_response :success
      assert_equal 'application/json', response.media_type
      assert_equal [{ 'id' => circle.id, 'name' => circle.name, 'artists_count' => 1 }, { 'new' => true, 'name' => '岸田' }], response.parsed_body
    end

    test 'options with an empty query and near puts the circles inside the artist name first' do
      Circle.create!(name: 'A サークル')
      near = Circle.create!(name: '幽閉サテライト')

      get options_admin_circles_path(near: '漢の幽閉サテライト')

      assert_equal [near.id, true], response.parsed_body.first.values_at('id', 'near')
    end

    test 'options does not offer a new circle for the same name in another spelling' do
      Circle.create!(name: '発熱巫女～ず')

      get options_admin_circles_path(q: '発熱巫女~ず')

      assert_equal(['発熱巫女～ず'], response.parsed_body.pluck('name'))
      assert(response.parsed_body.none? { |option| option['new'] })
    end

    test 'options does not offer a new circle when the policy refuses to create one' do
      CirclePolicy.alias_method :original_create?, :create?
      CirclePolicy.define_method(:create?) { false }

      begin
        get options_admin_circles_path(q: '作れないサークル')

        assert_equal [], response.parsed_body
      ensure
        CirclePolicy.alias_method :create?, :original_create?
        CirclePolicy.remove_method :original_create?
      end
    end

    # 拡張子や ?format= では呼べない（ほかの JSON の口と同じ）
    test 'options refuses a format in the path or the query' do
      get '/admin/circles/options.json'

      assert_response :not_found

      get '/admin/circles/options?format=json'

      assert_response :not_found
    end
  end
end
