# frozen_string_literal: true

require 'test_helper'

module Admin
  class DisplayArtistCirclesTest < ActiveSupport::TestCase
    setup do
      @artist = create_display_artist(name: '付け替えのアーティスト')
      @old = Circle.create!(name: '古いサークル')
      @old.display_artists << @artist
      @editor = DisplayArtistCircles.new(@artist, actor_name: 'tester')
    end

    test 'replaces the circles by id and logs the names before and after' do
      chosen = Circle.create!(name: '選んだサークル')

      result = @editor.replace(ids: ['', chosen.id], new_names: [])

      assert result.ok?
      assert result.changed
      assert_equal [chosen], @artist.reload.circles.to_a
      log = ChangeLog.where(resource_key: 'display_artist').sole
      assert_equal({ 'label' => 'サークル', 'before' => '古いサークル', 'after' => '選んだサークル' }, log.changed_fields['circles'])
      assert_nil log.changed_fields['created_circles']
    end

    test 'creates a new circle on save, in the same transaction, and logs both records' do
      assert_difference -> { Circle.count }, 1 do
        @result = @editor.replace(ids: [@old.id], new_names: ['  新しい  サークル '])
      end

      assert_equal ['新しい サークル'], @result.created_names
      created = Circle.find_by!(name: '新しい サークル')
      assert_equal [@old, created], @artist.reload.circles.to_a
      assert_equal 'create', ChangeLog.where(resource_key: 'circle', record_id: created.id).sole.event
      artist_log = ChangeLog.where(resource_key: 'display_artist').sole
      assert_equal '古いサークル/新しい サークル', artist_log.changed_fields['circles']['after']
      assert_equal '新しい サークル', artist_log.changed_fields['created_circles']['after']
    end

    test 'refuses a new name that is the same as an existing circle, and changes nothing' do
      Circle.create!(name: '発熱巫女～ず')

      assert_no_difference [-> { Circle.count }, -> { ChangeLog.count }] do
        @result = @editor.replace(ids: [], new_names: ['発熱巫女~ず'])
      end

      assert_equal ['「発熱巫女~ず」は、もうある「発熱巫女～ず」と同じ名前です。候補から選んでください。'], @result.errors
      assert_equal [@old], @artist.reload.circles.to_a
    end

    test 'refuses an unknown id, and changes nothing' do
      assert_no_difference [-> { Circle.count }, -> { ChangeLog.count }] do
        @result = @editor.replace(ids: [SecureRandom.uuid], new_names: ['作られないサークル'])
      end

      assert_match(/選んだサークルが見つかりません/, @result.errors.sole)
      assert_equal [@old], @artist.reload.circles.to_a
    end

    test 'the same circles is no change and logs nothing' do
      assert_no_difference -> { ChangeLog.count } do
        @result = @editor.replace(ids: ['', @old.id, @old.id], new_names: ['', ' '])
      end

      assert @result.ok?
      assert_not @result.changed
    end

    test 'only the blank id removes every circle' do
      result = @editor.replace(ids: [''], new_names: nil)

      assert result.changed
      assert_empty @artist.reload.circles
      assert_nil ChangeLog.where(resource_key: 'display_artist').sole.changed_fields['circles']['after']
    end

    # 履歴が書けなかったら、作ったサークルも付け替えも残さない（空のサークルを生まない）
    test 'a failing log rolls back the new circle and the links' do
      with_singleton_method(ChangeLog, :record_update!, ->(**) { raise ActiveRecord::RecordInvalid, ChangeLog.new }) do
        assert_no_difference -> { Circle.count } do
          @result = @editor.replace(ids: [], new_names: ['残らないサークル'])
        end
      end

      assert_not @result.ok?
      assert_equal [@old], @artist.reload.circles.to_a
    end

    test 'a circle created at the same moment by someone else is reported, not raised' do
      with_singleton_method(Circle, :create!, ->(**) { raise ActiveRecord::RecordNotUnique }) do
        @result = @editor.replace(ids: [], new_names: ['同時のサークル'])
      end

      assert_equal ['ほかの保存と重なりました。開き直して、もう一度選んでください。'], @result.errors
    end

    # 確かめてから付けるまでの間に、選んだサークルが消された（空のサークルの削除と重なった）
    test 'a circle deleted just before the save is reported as not found, not raised' do
      chosen = Circle.create!(name: '直前に消されるサークル')
      @artist.define_singleton_method(:circles=) { |_circles| raise ActiveRecord::InvalidForeignKey }

      result = @editor.replace(ids: [@old.id, chosen.id], new_names: [])

      assert_equal ['選んだサークルが見つかりません（消された可能性があります）。開き直してください。'], result.errors
    end

    # 2 つのタブで保存したとき、あとの保存の履歴の「前」は、前の保存の結果になる
    test 'the log keeps what another tab saved in the meantime as before' do
      @artist.circles.load
      other_tab = Circle.create!(name: '別のタブで足したサークル')
      DisplayArtist.find(@artist.id).circles << other_tab
      this_tab = Circle.create!(name: 'このタブで足すサークル')

      result = @editor.replace(ids: [@old.id, this_tab.id], new_names: [])

      assert result.changed
      log = ChangeLog.recent_first.first
      assert_equal '古いサークル/別のタブで足したサークル', log.changed_fields['circles']['before']
      assert_equal '古いサークル/このタブで足すサークル', log.changed_fields['circles']['after']
    end

    test 'link_if_empty links the circle and logs it' do
      artist = create_display_artist(name: 'サークルのないアーティスト')

      assert DisplayArtistCircles.new(artist, actor_name: 'tester').link_if_empty(@old)

      assert_equal [@old], artist.reload.circles.to_a
      log = ChangeLog.where(resource_key: 'display_artist', record_id: artist.id).sole
      assert_equal 'tester', log.actor_name
      assert_equal({ 'label' => 'サークル', 'before' => nil, 'after' => '古いサークル' }, log.changed_fields['circles'])
    end

    test 'link_if_empty leaves a circle linked in the meantime' do
      artist = create_display_artist
      artist.circles.load
      DisplayArtist.find(artist.id).circles << @old

      assert_no_difference -> { ChangeLog.count } do
        assert_not DisplayArtistCircles.new(artist, actor_name: 'tester').link_if_empty(Circle.create!(name: '後から付けるサークル'))
      end
      assert_equal [@old], artist.reload.circles.to_a
    end

    test 'link_if_empty skips an artist deleted in the meantime' do
      artist = create_display_artist
      DisplayArtist.find(artist.id).destroy!

      assert_not DisplayArtistCircles.new(artist, actor_name: 'tester').link_if_empty(@old)
    end

    test 'link_if_empty skips a circle deleted in the meantime' do
      artist = create_display_artist
      circle = Circle.create!(name: '消されるサークル')
      Circle.find(circle.id).destroy!

      assert_no_difference -> { ChangeLog.count } do
        assert_not DisplayArtistCircles.new(artist, actor_name: 'tester').link_if_empty(circle)
      end
      assert_empty artist.reload.circles
    end
  end
end
