ENV['RAILS_ENV'] ||= 'test'
require_relative '../config/environment'
require 'rails/test_help'
require 'securerandom'

module ActiveSupport
  class TestCase
    include ActiveJob::TestHelper

    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Detect N+1 queries during tests via prosopite.
    setup { Prosopite.scan }
    teardown { Prosopite.finish }

    # Add more helper methods to be used by all tests here...
    # minitest 6 には stub がないので、特異メソッドを差し替えて、終わったら元に戻す
    def with_singleton_method(klass, name, implementation)
      owned = klass.singleton_class.method_defined?(name, false) || klass.singleton_class.private_method_defined?(name, false)
      original = klass.method(name)
      klass.define_singleton_method(name, &implementation)
      yield
    ensure
      owned ? klass.define_singleton_method(name, original) : klass.singleton_class.remove_method(name)
    end

    # 偽ブラウザで、最初の読み取りの途中にページが移動したことにする。2 回目からは普通に読める
    def navigate_during_first_read(browser, reader)
      navigated = false
      browser.define_singleton_method(reader) do |selector|
        next super(selector) if navigated

        navigated = true
        raise Ferrum::ExecutionContextDestroyedError.new({ 'message' => 'Inspected target navigated or closed' })
      end
    end

    def assert_policy_permits(policy, *actions)
      actions.each do |action|
        assert policy.public_send(action), "Expected #{policy.class} to permit #{action}"
      end
    end

    def assert_policy_forbids(policy, *actions)
      actions.each do |action|
        assert_not policy.public_send(action), "Expected #{policy.class} to forbid #{action}"
      end
    end

    def assert_scope_resolves_all(scope_class)
      records = [Object.new]
      scope = Object.new
      scope.define_singleton_method(:all) { records }

      assert_same records, scope_class.new(nil, scope).resolve
    end

    def create_original(**attributes)
      defaults = {
        code: "orig-#{SecureRandom.hex(6)}",
        title: '東方テスト作品',
        short_title: '試',
        original_type: 'windows',
        series_order: 99.0
      }
      Original.create!(defaults.merge(attributes))
    end

    def create_original_song(original: create_original, **attributes)
      defaults = {
        code: "song-#{SecureRandom.hex(6)}",
        original:,
        title: 'テスト原曲',
        composer: 'ZUN',
        track_number: 1
      }
      OriginalSong.create!(defaults.merge(attributes))
    end

    def create_display_artist(**attributes)
      defaults = {
        karaoke_type: 'DAM',
        name: "テストアーティスト #{SecureRandom.hex(4)}",
        url: "https://example.com/artists/#{SecureRandom.hex(8)}"
      }
      DisplayArtist.create!(defaults.merge(attributes))
    end

    def create_song(display_artist: create_display_artist, **attributes)
      defaults = {
        display_artist:,
        karaoke_type: display_artist.karaoke_type,
        title: "テスト楽曲 #{SecureRandom.hex(4)}",
        url: "https://example.com/songs/#{SecureRandom.hex(8)}"
      }
      Song.create!(defaults.merge(attributes))
    end

    def create_delivery_model(**attributes)
      defaults = {
        name: "テスト機種 #{SecureRandom.hex(4)}",
        karaoke_type: 'DAM',
        order: (KaraokeDeliveryModel.maximum(:order) || 0) + 1
      }
      KaraokeDeliveryModel.create!(defaults.merge(attributes))
    end

    def capture_sql_statements
      statements = []
      subscriber = ActiveSupport::Notifications.subscribe('sql.active_record') do |*args|
        payload = args.last
        next if payload[:name].in?(%w[SCHEMA TRANSACTION])

        statements << payload[:sql].squish
      end
      yield
      statements
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber) if subscriber
    end
  end
end

module ActionDispatch
  class IntegrationTest
    # 一覧のクエリの予算（ページ全体・結果の枠だけ）。呼ぶ前に 3 件ほど作っておく
    # （1 件では N+1 が同じ形のクエリの繰り返しにならず、Prosopite が拾えない）
    LIST_PAGE_QUERY_BUDGET = 10
    LIST_FRAME_QUERY_BUDGET = 6

    def assert_admin_list_query_budget(path, frame_path: path)
      page = capture_sql_statements { get path }
      assert_response :success
      frame = capture_sql_statements { get frame_path, headers: { 'Turbo-Frame' => Admin::RecordsHelper::LIST_FRAME } }
      assert_response :success

      assert_operator page.size, :<=, LIST_PAGE_QUERY_BUDGET, page.join("\n")
      assert_operator frame.size, :<=, LIST_FRAME_QUERY_BUDGET, frame.join("\n")
    end

    # 確認ダイアログは、その画面が読み込む JS が解釈する属性でなければ黙って効かない
    # （Turbo を入れていない画面の data-turbo-confirm は無視され、確認なしで実行された）。
    # 画面は Turbo（admin_next.js）を読み、確認は data-turbo-confirm で出す。rails-ujs の data-confirm は解釈されない
    # Turbo を切ったフォーム（data-turbo="false"）では Turbo が data-turbo-confirm を読まないので、confirm-submit が付いていることも確かめる
    # （書き出しの操作ページで、属性はあるのに確認なしで削除が走った）
    def assert_confirmation_prompt(selector, message)
      assert_select 'script[src*="/admin_next"]'
      elements = assert_select "#{selector}[data-turbo-confirm=?]", message
      assert_select "#{selector}[data-confirm]", count: 0
      elements.each do |element|
        form = element.name == 'form' ? element : element.ancestors('form').first
        next unless form && form['data-turbo'] == 'false'

        assert_includes form['data-controller'].to_s.split, 'confirm-submit', 'Turbo を切ったフォームの確認は confirm-submit が出す'
        assert_includes form['data-action'].to_s.split, 'submit->confirm-submit#submit', 'Turbo を切ったフォームの確認は confirm-submit が出す'
      end
    end
  end
end
