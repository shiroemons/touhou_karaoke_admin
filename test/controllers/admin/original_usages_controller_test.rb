require 'test_helper'

module Admin
  class OriginalUsagesControllerTest < ActionDispatch::IntegrationTest
    setup do
      Prosopite.pause do
        @work = create_original(code: 'U1', title: '東方使用録 ～ Usage', short_title: '東方使用録', series_order: 1)
        @first, @second, @unused = %w[一面の原曲 二面の原曲 三面の原曲].each.with_index(1).map do |title, number|
          create_original_song(original: @work, code: "U1-#{number}", title:, track_number: number)
        end
        other = create_original(code: 'U9', title: 'その他', short_title: 'その他', original_type: 'other')
        @unspecified = create_original_song(original: other, code: 'U9-1', title: 'オリジナル')

        create_song.original_songs = [@first, @second]
        create_song.original_songs = [@second]
        create_song.original_songs = [@unspecified]
        create_song
      end
    end

    test 'the chart shows each work with its bar, its cells and its original songs' do
      get admin_original_usage_path

      assert_response :success
      assert_select 'h1', text: '使用曲数'
      assert_select 'nav[data-admin-list-tabs] a[aria-current="page"]', text: '使用曲数'
      assert_select '[data-admin-nav] [aria-current="page"]', text: /原曲/
      assert_select 'li[data-admin-usage-work="U1"]' do
        assert_select 'summary .usage-name', text: '東方使用録'
        assert_select 'summary .usage-count', text: '2曲'
        # 1 マスが原曲 1 曲。曲番順に並び、0 曲のマスも出す
        assert_select 'summary .usage-cell', 3
        assert_select 'summary .usage-cell[data-level="1"][title=?]', '二面の原曲 2曲'
        assert_select 'summary .usage-cell[data-level="0"][title=?]', '三面の原曲 0曲'
        assert_equal(%w[二面の原曲 一面の原曲 三面の原曲], css_select('li[data-admin-usage-work="U1"] ol .usage-name').map { |name| name.text.strip })
        # 使われていない原曲は、押せる行にも棒にもしない
        assert_select 'li[data-admin-usage-song="U1-3"] a', 0
        assert_select 'li[data-admin-usage-song="U1-3"] .usage-bar > span', 0
      end
      assert_select '[data-admin-usage-unspecified] a', text: 'オリジナル 1曲'
      assert_select 'li[data-admin-usage-work="U9"]', 0
    end

    # 原作と、開いた中の原曲の棒は、同じ基準（いちばん多い原作）で描く。違うと、1 曲の棒が原作全体より長く見える
    test 'the bars of a work and its original songs share one scale' do
      Prosopite.pause { 2.times { create_song.original_songs = [@first] } }

      get admin_original_usage_path

      bar = ->(row) { css_select("#{row} .usage-bar > span").first['style'] }
      assert_equal 'inline-size: 100.0%', bar.call('li[data-admin-usage-work="U1"] summary')
      assert_equal 'inline-size: 75.0%', bar.call('li[data-admin-usage-song="U1-1"]')
      assert_equal 'inline-size: 50.0%', bar.call('li[data-admin-usage-song="U1-2"]')
    end

    # 画面の数字は、どれも押した先の一覧の件数と一致する
    test 'every number matches the list it links to' do
      paths = [admin_original_usage_path, admin_original_usage_path(by: 'songs'), admin_original_usage_path(by: 'songs', order: 'original')]
      # 画面を続けて開くので、画面をまたいだ同じクエリは数えない
      Prosopite.pause do
        links = paths.flat_map do |path|
          get path
          css_select('[data-admin-original-usage] a[data-admin-count]').map { |link| [link['href'], link['data-admin-count']] }
        end.uniq

        # 全体の件数 4 つ・原作 1 つ・原曲 2 つ・オリジナル 1 つ
        assert_equal 8, links.size
        links.each do |href, count|
          get href

          assert_response :success
          assert_equal count, css_select('[data-admin-list-count]').first['data-admin-list-count'], href
        end
      end
    end

    test 'the switches keep each other and leave the first choice out of the URL' do
      get admin_original_usage_path(by: 'songs')

      assert_select '[data-admin-original-usage="songs"] li[data-admin-usage-song]', 2
      assert_select '[data-admin-usage-switch="by"] a[aria-current="true"]', text: '原曲ごと'
      assert_select '[data-admin-usage-switch="by"] a[href=?]', admin_original_usage_path, text: '原作ごと'
      assert_select '[data-admin-usage-switch="order"] a[href=?]', admin_original_usage_path(by: 'songs', order: 'original'), text: '原曲順'

      get admin_original_usage_path(by: 'songs', order: 'original')

      # 原曲順では、使われていない原曲も含めて全部を出す
      assert_equal(%w[U1-1 U1-2 U1-3], css_select('li[data-admin-usage-song]').pluck('data-admin-usage-song'))
      assert_select '.usage-heading', text: '東方使用録'
    end

    test 'an unknown choice falls back to the first one' do
      ['?by=unknown&order=', '?by[x]=1&order[]=original'].each do |query|
        get "#{admin_original_usage_path}#{query}"

        assert_response :success
        assert_select '[data-admin-original-usage="works"]'
        assert_select '[data-admin-usage-switch="order"] a[aria-current="true"]', text: '多い順'
      end
    end

    # 「オリジナル」だけが紐付いているときも、原曲がまだないとは言わない
    test 'the chart says so when no song is linked to a touhou original song' do
      SongsOriginalSong.where(original_song_code: [@first, @second].map(&:code)).delete_all

      get admin_original_usage_path

      assert_select '[data-admin-usage-empty]', text: '東方の原曲を紐付けた配信曲は、まだありません。'
      assert_select '[data-admin-usage-switch]', 0
      assert_select '[data-admin-usage-unspecified] a', text: 'オリジナル 1曲'
    end

    # 原作と原曲の数だけ問い合わせない
    test 'the chart stays within its query budget' do
      statements = capture_sql_statements { get admin_original_usage_path }

      assert_response :success
      assert_operator statements.size, :<=, 14, statements.join("\n")
    end
  end
end
