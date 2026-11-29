require 'test_helper'

module Admin
  class DamArtistUrlsControllerTest < ActionDispatch::IntegrationTest
    RESULTS_FRAME = { 'Turbo-Frame' => 'admin-results' }.freeze

    # --- 一覧 ---

    test 'the list is on the new layout with its own search bar and a results frame' do
      create_dam_artist_url(url: 'https://example.com/dam/list')

      get admin_dam_artist_urls_path

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      # 検索は URL の部分一致なので、URL に入っている artistCode でも当たる
      assert_select 'input[type="search"][placeholder=?]', 'URL・artistCode'
      assert_select 'turbo-frame#admin-results[target="_top"]' do
        assert_select 'table caption', text: /DAMアーティストURLの一覧/
        assert_select 'a.row-link', text: 'https://example.com/dam/list'
      end
    end

    test 'the tabs mark the DAM artist URLs and the menu keeps DAM候補 as the current place' do
      get admin_dam_artist_urls_path

      assert_select 'nav[data-admin-list-tabs] a[aria-current="page"]', text: 'DAMアーティストURL'
      assert_select 'nav[data-admin-list-tabs] a[href=?]', admin_dam_songs_path, text: 'DAM候補'
      assert_select '[data-admin-nav] [aria-current="page"]', text: /DAM候補/
    end

    test 'a results frame request renders only the frame' do
      create_dam_artist_url(url: 'https://example.com/dam/frame')

      get admin_dam_artist_urls_path(q: 'frame'), headers: RESULTS_FRAME

      assert_response :success
      assert_select '.app-sidebar, .app-header, form#admin-search', 0
      assert_select 'a.row-link', text: 'https://example.com/dam/frame'
    end

    test 'the list stays within its query budget' do
      Prosopite.pause do
        3.times do |index|
          url = create_dam_artist_url(url: "https://example.com/dam/budget-#{index}").url
          create_display_artist(url:) if index.zero?
        end
      end

      assert_admin_list_query_budget(admin_dam_artist_urls_path, frame_path: admin_dam_artist_urls_path(q: 'budget'))
    end

    test 'a registered row shows a check linking to the artist and an unregistered row shows the badge' do
      registered = create_dam_artist_url(url: 'https://example.com/dam/registered')
      artist = create_display_artist(url: registered.url)
      unregistered = create_dam_artist_url(url: 'https://example.com/dam/unregistered')
      # 同じ URL でも DAM 以外のアーティストは登録済みにしない
      create_display_artist(karaoke_type: 'JOYSOUND', url: unregistered.url)

      get admin_dam_artist_urls_path, headers: RESULTS_FRAME

      assert_select "tr[data-admin-record='#{registered.id}']" do
        assert_select 'a.row-link[href=?]', admin_dam_artist_url_path(registered)
        assert_select 'a[data-admin-registered][href=?]', admin_display_artist_path(artist), text: /\A登録済み/
        assert_select 'a[data-admin-registered] .sr-only', text: '（アーティストを見る）'
        assert_select 'time[datetime]'
      end
      assert_select "tr[data-admin-record='#{unregistered.id}'] [data-admin-unregistered]", text: '未登録'
      assert_select "tr[data-admin-record='#{unregistered.id}'] a[data-admin-registered]", 0
    end

    test 'the search finds a URL by its artist code, as the placeholder says' do
      create_dam_artist_url(url: 'https://www.clubdam.com/karaokesearch/artistleaf.html?artistCode=303')
      create_dam_artist_url(url: 'https://www.clubdam.com/karaokesearch/artistleaf.html?artistCode=404')

      get admin_dam_artist_urls_path(q: '303'), headers: RESULTS_FRAME

      assert_select '[data-admin-artist-code]', text: /=303\z/
      assert_select '[data-admin-artist-code]', text: /=404\z/, count: 0
    end

    test 'a row names the registered artist, and shows the artist code because every URL starts the same' do
      registered = create_dam_artist_url(url: "https://www.clubdam.com/karaokesearch/artistleaf.html?artistCode=101")
      create_display_artist(name: '登録済みの名前', url: registered.url)
      unregistered = create_dam_artist_url(url: "https://www.clubdam.com/karaokesearch/artistleaf.html?artistCode=202")

      get admin_dam_artist_urls_path, headers: RESULTS_FRAME

      assert_select "tr[data-admin-record='#{registered.id}']" do
        assert_select 'a.row-link[title=?]', registered.url, text: '登録済みの名前'
        assert_select '[data-admin-artist-code]', text: /=101\z/
      end
      assert_select "tr[data-admin-record='#{unregistered.id}']" do
        assert_select 'a.row-link', text: unregistered.url
        assert_select '[data-admin-artist-code]', text: /=202\z/
      end
    end

    test 'the unregistered chip toggles without a count' do
      create_dam_artist_url(url: 'https://example.com/dam/chip-unregistered')
      registered = create_dam_artist_url(url: 'https://example.com/dam/chip-registered')
      create_display_artist(url: registered.url)

      get admin_dam_artist_urls_path, headers: RESULTS_FRAME
      assert_select 'button[aria-pressed="false"][data-admin-chip="未登録"]'

      get admin_dam_artist_urls_path(filters: { registration: 'unregistered' }), headers: RESULTS_FRAME
      assert_select 'button[aria-pressed="true"][data-admin-chip="未登録"]'
      assert_select 'a.row-link', text: 'https://example.com/dam/chip-unregistered'
      assert_select 'a.row-link', text: 'https://example.com/dam/chip-registered', count: 0
    end

    test 'the list is newest first and sorts by URL and date only' do
      create_dam_artist_url(url: 'https://example.com/dam/old', created_at: 3.days.ago)
      create_dam_artist_url(url: 'https://example.com/dam/new', created_at: 1.day.ago)

      get admin_dam_artist_urls_path, headers: RESULTS_FRAME

      titles = css_select('a.row-link').map { |link| link.text.strip }
      assert_equal %w[https://example.com/dam/new https://example.com/dam/old], titles
      assert_select 'button[data-admin-sort]', 2
      assert_select 'button[data-admin-sort="url"]'
      assert_select 'button[data-admin-sort="created_at"]'
    end

    test 'a search matches the URL' do
      create_dam_artist_url(url: 'https://example.com/dam/alpha')
      create_dam_artist_url(url: 'https://example.com/dam/beta')

      get admin_dam_artist_urls_path(q: 'alpha'), headers: RESULTS_FRAME

      assert_select 'a.row-link', count: 1, text: 'https://example.com/dam/alpha'
    end

    # --- 詳細・追加・編集 ---

    test 'the detail page shows the URL, the registration and the edit button' do
      dam_artist_url = create_dam_artist_url(url: 'https://example.com/dam/detail')
      artist = create_display_artist(name: '登録先のアーティスト', url: dam_artist_url.url)

      get admin_dam_artist_url_path(dam_artist_url)

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'h1 a[href=?][target="_blank"]', 'https://example.com/dam/detail'
      assert_select '[data-admin-detail-registration="registered"] a[href=?]', admin_display_artist_path(artist), text: /登録先のアーティスト/
      # ✓ だけでなく文字の「登録済み」を出し、名前のリンクとは分ける（✓ だけが 1 行になっていた）
      assert_select '[data-admin-detail-registration="registered"] p > span', text: '登録済み'
      assert_select 'a[href=?]', edit_admin_dam_artist_url_path(dam_artist_url)
    end

    test 'the detail page marks an unregistered URL' do
      get admin_dam_artist_url_path(create_dam_artist_url)

      assert_select '[data-admin-detail-registration="unregistered"]', text: /未登録/
    end

    test 'the list offers adding a URL, and the new page creates one' do
      get admin_dam_artist_urls_path
      assert_select 'a[data-admin-new-link][href=?]', new_admin_dam_artist_url_path, text: /追加/

      get new_admin_dam_artist_url_path
      assert_response :success
      assert_select 'script[src*="/admin_next"]'

      assert_difference -> { DamArtistUrl.count }, 1 do
        post admin_dam_artist_urls_path, params: { dam_artist_url: { url: 'https://example.com/dam/new-url' } }
      end
      assert_redirected_to admin_dam_artist_url_path(DamArtistUrl.find_by!(url: 'https://example.com/dam/new-url'))
    end

    test 'the edit page opens on the new layout and changes the URL' do
      dam_artist_url = create_dam_artist_url(url: 'https://example.com/dam/before')

      get edit_admin_dam_artist_url_path(dam_artist_url)
      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'input[name="dam_artist_url[url]"]'

      patch admin_dam_artist_url_path(dam_artist_url), params: { dam_artist_url: { url: 'https://example.com/dam/after' } }
      assert_redirected_to admin_dam_artist_url_path(dam_artist_url)
      assert_equal 'https://example.com/dam/after', dam_artist_url.reload.url
    end

    private

    def create_dam_artist_url(**attributes)
      DamArtistUrl.create!({ url: "https://example.com/dam/#{SecureRandom.hex(8)}" }.merge(attributes))
    end
  end
end
