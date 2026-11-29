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

      assert_equal ['同じ名前のサークルが同時に作られました。開き直して、候補から選んでください。'], @result.errors
    end

    private

    # minitest 6 には stub がないので、特異メソッドを差し替えて、終わったら元に戻す
    def with_singleton_method(klass, name, implementation)
      owned = klass.singleton_class.method_defined?(name, false) || klass.singleton_class.private_method_defined?(name, false)
      original = klass.method(name)
      klass.define_singleton_method(name, &implementation)
      yield
    ensure
      owned ? klass.define_singleton_method(name, original) : klass.singleton_class.remove_method(name)
    end
  end
end
