require 'test_helper'

module Admin
  class NavigationTest < ActiveSupport::TestCase
    ITEMS = Navigation::GROUPS.flat_map(&:items)

    test 'tabs and detail screens light up their parent item' do
      assert_equal :songs, Navigation.current_item('songs').key
      assert_equal :songs, Navigation.current_item('song_with_dam_ouchikaraokes').key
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

    test 'an item opens with Turbo once its first controller is on the new layout' do
      assert Navigation.next_screen?(:home)
      # 一覧はリソースの定義に list: があれば切り替え済み
      assert_predicate ResourceRegistry.fetch(:song).list, :present?
      assert Navigation.next_screen?(:songs)
      # 独自のコントローラーの画面は、コントローラーが next_screen? を返せば切り替え済み
      assert Navigation.next_screen?(:original_link)
      assert_not Navigation.next_screen?(:unknown)
      ITEMS.each { |item| assert "Admin::#{item.controllers.first.camelize}Controller".safe_constantize, item.key }
    end
  end
end
