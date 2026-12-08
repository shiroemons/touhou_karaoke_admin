require 'test_helper'

module Admin
  class KaraokeDeliveryModelsControllerTest < ActionDispatch::IntegrationTest
    RESULTS_FRAME = { 'Turbo-Frame' => 'admin-results' }.freeze

    setup do
      # 並びの検証が他のデータに左右されないよう、既存の機種は消してから始める
      Prosopite.pause { KaraokeDeliveryModel.destroy_all }
    end

    # --- 一覧 ---

    test 'the list is on the new layout with every model on one page and no search bar' do
      create_delivery_model(name: '一覧の機種')

      get admin_karaoke_delivery_models_path

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'form#admin-search', 0
      assert_select '[data-controller="global-search"]'
      assert_select 'turbo-frame#admin-results[target="_top"]' do
        assert_select 'table caption', text: /配信機種の一覧/
        assert_select 'a.row-link', text: '一覧の機種'
      end
      assert_select 'nav[aria-label="現在地"] ol li[aria-current="page"]', text: '配信機種'
    end

    test 'a results frame request renders only the frame' do
      create_delivery_model(name: '枠だけ')

      get admin_karaoke_delivery_models_path, headers: RESULTS_FRAME

      assert_response :success
      assert_select '.app-sidebar, .app-header, form#admin-search', 0
      assert_select 'a.row-link', text: '枠だけ'
    end

    test 'more than a page of models still fits on one page' do
      Prosopite.pause { 60.times { |index| create_delivery_model(name: "多い機種 #{index}") } }

      get admin_karaoke_delivery_models_path, headers: RESULTS_FRAME

      assert_select 'a.row-link', 60
      assert_select 'nav[aria-label="ページ送り"]', 0
    end

    test 'a row shows the name, the kind badge and the display order' do
      model = create_delivery_model(name: '列の機種', karaoke_type: 'JOYSOUND', order: 7)

      get admin_karaoke_delivery_models_path, headers: RESULTS_FRAME

      assert_select "tr[data-admin-record='#{model.id}']" do
        assert_select 'a.row-link', text: '列の機種'
        assert_select '[data-admin-kind="joy"]', text: /JOYSOUND/
        assert_select 'td .tabular-nums', text: '7'
      end
    end

    test 'the list is ordered by display order and the name and order headers sort' do
      create_delivery_model(name: 'ろ', order: 3)
      create_delivery_model(name: 'あ', order: 2)
      create_delivery_model(name: 'い', order: 1)

      get admin_karaoke_delivery_models_path, headers: RESULTS_FRAME
      assert_equal %w[い あ ろ], row_names
      assert_select 'button[data-admin-sort]', 2
      assert_select 'th[aria-sort="ascending"] button[data-admin-sort="order"]'

      get admin_karaoke_delivery_models_path(sort: 'name', direction: 'asc'), headers: RESULTS_FRAME
      assert_equal %w[あ い ろ], row_names

      get admin_karaoke_delivery_models_path(sort: 'order', direction: 'desc'), headers: RESULTS_FRAME
      assert_equal %w[ろ あ い], row_names
    end

    test 'the kind segment narrows the list to one karaoke type' do
      create_delivery_model(name: 'DAM の機種', karaoke_type: 'DAM')
      create_delivery_model(name: 'JOY の機種', karaoke_type: 'JOYSOUND')
      create_delivery_model(name: 'うたスキの機種', karaoke_type: 'JOYSOUND(うたスキ)')

      get admin_karaoke_delivery_models_path, headers: RESULTS_FRAME
      # 選択肢の名前は種別のバッジにそろえる。うたスキの機種も絞り込める
      assert_equal(%w[全種別 DAM JOYSOUND うたスキ], css_select('button[data-admin-segment]').map { |button| button.text.strip })
      assert_select 'a.row-link', 3

      get admin_karaoke_delivery_models_path(filters: { karaoke_type: 'DAM' }), headers: RESULTS_FRAME
      assert_select 'a.row-link', count: 1, text: 'DAM の機種'
      assert_select 'a.row-link', text: 'JOY の機種', count: 0

      get admin_karaoke_delivery_models_path(filters: { karaoke_type: 'JOYSOUND(うたスキ)' }), headers: RESULTS_FRAME
      assert_equal ['うたスキの機種'], row_names
    end

    test 'the list stays within its query budget' do
      Prosopite.pause { 3.times { |index| create_delivery_model(name: "予算 #{index}") } }

      assert_admin_list_query_budget(admin_karaoke_delivery_models_path)
    end

    # --- 詳細 ---

    test 'the detail page shows the heading, the position, the song count and the edit button' do
      create_delivery_model(name: '先の機種', order: 1)
      model = create_delivery_model(name: '詳細の機種', karaoke_type: 'JOYSOUND', order: 2)
      create_delivery_model(name: '後の機種', order: 3)
      Prosopite.pause { 2.times { create_song.karaoke_delivery_models << model } }

      get admin_karaoke_delivery_model_path(model)

      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'h1', text: '詳細の機種'
      assert_select '[data-admin-kind="joy"]'
      assert_select '[data-admin-detail-position="2"][data-admin-detail-total="3"]', text: '2 / 全 3'
      assert_select '[data-admin-detail-songs="2"]', text: '2曲'
      assert_select 'a[href=?]', edit_admin_karaoke_delivery_model_path(model)
    end

    test 'the detail page offers the four reorder buttons that post to the member operations' do
      create_delivery_model(order: 1)
      model = create_delivery_model(order: 2)
      create_delivery_model(order: 3)

      get admin_karaoke_delivery_model_path(model)

      %w[move_to_top move_higher move_lower move_to_bottom].each do |key|
        path = operation_admin_karaoke_delivery_model_path(model, operation: key)
        assert_select "form[method='post'][action=?][data-admin-reorder='#{key}'] button:not([disabled])", path
      end
      assert_select 'form[data-turbo-confirm]', 0
    end

    test 'the first model cannot go to the top or up, and the last cannot go down or to the bottom' do
      first = create_delivery_model(order: 1)
      create_delivery_model(order: 2)
      last = create_delivery_model(order: 3)

      get admin_karaoke_delivery_model_path(first)
      assert_select "[data-admin-reorder='move_to_top'] button[disabled]"
      assert_select "[data-admin-reorder='move_higher'] button[disabled]"
      assert_select "[data-admin-reorder='move_lower'] button:not([disabled])"
      assert_select "[data-admin-reorder='move_to_bottom'] button:not([disabled])"

      get admin_karaoke_delivery_model_path(last)
      assert_select "[data-admin-reorder='move_to_top'] button:not([disabled])"
      assert_select "[data-admin-reorder='move_higher'] button:not([disabled])"
      assert_select "[data-admin-reorder='move_lower'] button[disabled]"
      assert_select "[data-admin-reorder='move_to_bottom'] button[disabled]"
    end

    # --- 並び替え ---

    test 'posting a reorder operation changes the order and returns to the detail page' do
      first = create_delivery_model(order: 1)
      second = create_delivery_model(order: 2)
      third = create_delivery_model(order: 3)
      detail = admin_karaoke_delivery_model_path(second)
      reorder = ->(model, key) { post operation_admin_karaoke_delivery_model_path(model, operation: key), headers: { 'Referer' => detail } }

      reorder.call(second, 'move_higher')
      assert_redirected_to detail
      assert_equal [second, first, third].map(&:id), KaraokeDeliveryModel.order(:order).ids

      reorder.call(second, 'move_to_bottom')
      assert_equal [first, third, second].map(&:id), KaraokeDeliveryModel.order(:order).ids

      reorder.call(second, 'move_lower') # 末尾では何も変わらない
      assert_equal [first, third, second].map(&:id), KaraokeDeliveryModel.order(:order).ids

      reorder.call(second, 'move_to_top')
      assert_equal [second, first, third].map(&:id), KaraokeDeliveryModel.order(:order).ids

      reorder.call(second, 'move_lower')
      assert_equal [first, second, third].map(&:id), KaraokeDeliveryModel.order(:order).ids

      follow_redirect!
      assert_select '[data-admin-detail-position="2"]'
    end

    # --- 追加と編集 ---

    test 'the list offers adding a model, and the new page creates one' do
      get admin_karaoke_delivery_models_path
      assert_select 'a[data-admin-new-link][href=?]', new_admin_karaoke_delivery_model_path, text: /追加/

      get new_admin_karaoke_delivery_model_path
      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'h1', text: '配信機種を追加'

      assert_difference -> { KaraokeDeliveryModel.count }, 1 do
        post admin_karaoke_delivery_models_path, params: { karaoke_delivery_model: { name: '新しい機種', karaoke_type: 'DAM' } }
      end
      assert_redirected_to admin_karaoke_delivery_model_path(KaraokeDeliveryModel.find_by!(name: '新しい機種'))
    end

    test 'an empty name is refused with the error summary on the new page' do
      assert_no_difference -> { KaraokeDeliveryModel.count } do
        post admin_karaoke_delivery_models_path, params: { karaoke_delivery_model: { name: '', karaoke_type: 'DAM', order: 200 } }
      end

      assert_response :unprocessable_content
      assert_select 'script[src*="/admin_next"]'
      assert_select '[data-admin-form-error-summary] a[href="#karaoke_delivery_model_name"]', text: /機種名/
      assert_select 'input[name="karaoke_delivery_model[name]"][aria-invalid="true"]'
    end

    test 'the edit page opens on the new layout and renames the model' do
      model = create_delivery_model(name: '改名前')

      get edit_admin_karaoke_delivery_model_path(model)
      assert_response :success
      assert_select 'script[src*="/admin_next"]'
      assert_select 'input[name="karaoke_delivery_model[name]"]'

      patch admin_karaoke_delivery_model_path(model), params: { karaoke_delivery_model: { name: '改名後' } }
      assert_redirected_to admin_karaoke_delivery_model_path(model)
      assert_equal '改名後', model.reload.name
    end

    # 種別の選択肢にうたスキがないと、編集フォームが空欄を選び、保存すると種別が書き換わる
    test 'the edit page keeps the utasuki kind selected' do
      model = create_delivery_model(name: 'うたスキの機種', karaoke_type: 'JOYSOUND(うたスキ)')

      get edit_admin_karaoke_delivery_model_path(model)

      assert_select 'select[name="karaoke_delivery_model[karaoke_type]"] option[selected]', text: 'JOYSOUND(うたスキ)'
    end

    private

    def row_names
      css_select('a.row-link').map { |link| link.text.strip }
    end
  end
end
