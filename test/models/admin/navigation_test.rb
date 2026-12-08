require 'test_helper'

module Admin
  class NavigationTest < ActiveSupport::TestCase
    ITEMS = Navigation::GROUPS.flat_map(&:items)

    test 'tabs and detail screens light up their parent item' do
      assert_equal :songs, Navigation.current_item('songs').key
      assert_equal :songs, Navigation.current_item('karaoke_song_delivery_url_bulk_edits').key
      assert_equal :original_songs, Navigation.current_item('originals').key
      assert_equal :dam_songs, Navigation.current_item('dam_artist_urls').key
      assert_equal :home, Navigation.current_item(:dashboard).key
      assert_nil Navigation.current_item('unknown')
    end

    test 'each controller belongs to one item only' do
      controllers = ITEMS.flat_map(&:controllers)

      assert_equal controllers.uniq, controllers
      assert_equal ITEMS.map(&:key).uniq, ITEMS.map(&:key)
    end

    test 'every item has a route and a lucide icon' do
      routes = Rails.application.routes.url_helpers

      ITEMS.each do |item|
        assert routes.public_send(item.path_helper).start_with?('/'), item.key
        assert IconsHelper::ICONS_PATH.join("#{item.icon}.svg").file?, item.icon
      end
    end

    test 'every controller of an item exists' do
      ITEMS.flat_map(&:controllers).each { |name| assert "Admin::#{name.camelize}Controller".safe_constantize, name }
    end

    test 'every tab has a route, and the tabs of a group share one menu item' do
      routes = Rails.application.routes.url_helpers

      Navigation::TABS.each do |tabs|
        tabs.each { |tab| assert routes.public_send(tab.path_helper).start_with?('/'), tab.label }
        items = tabs.map { |tab| Navigation.current_item(tab.controller) }.uniq

        assert_equal 1, items.size, tabs.map(&:label).join('・')
        assert_not_nil items.first
      end
    end

    # 一覧のタブは、押した先の見出しと同じ名前にする
    test 'a tab of a list has the name of the list' do
      resources = ResourceRegistry.all.values.index_by(&:route_name)

      Navigation::TABS.flatten.each do |tab|
        resource = resources[tab.controller]
        assert_equal resource.label, tab.label if resource
      end
    end

    test 'a screen finds the tabs it belongs to' do
      assert_equal %w[original_songs originals original_usages], Navigation.tabs('originals').map(&:controller)
      assert_empty Navigation.tabs('songs')
    end
  end
end
