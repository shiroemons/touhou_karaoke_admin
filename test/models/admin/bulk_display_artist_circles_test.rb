# frozen_string_literal: true

require 'test_helper'

module Admin
  class BulkDisplayArtistCirclesTest < ActiveSupport::TestCase
    setup do
      @plain = create_display_artist(name: 'サークルのないアーティスト')
      @linked = create_display_artist(name: 'サークルのあるアーティスト')
      @old = Circle.create!(name: '前からのサークル')
      @linked.circles << @old
    end

    test 'adds an existing and a new circle to every artist, keeping the circles they have' do
      existing = Circle.create!(name: '登録済みのサークル')

      assert_difference -> { Circle.count }, 1 do
        @result = add(ids: [existing.id], new_names: ['東方スペルバブル'])
      end

      created = Circle.find_by!(name: '東方スペルバブル')
      assert_equal [%w[登録済みのサークル 東方スペルバブル], 2, 0], [@result.circle_names, @result.added_count, @result.unchanged_count]
      assert_equal [existing, created], @plain.reload.circles.to_a
      assert_equal [@old, existing, created], @linked.reload.circles.to_a
      log = ChangeLog.where(resource_key: 'display_artist', record_id: @linked.id).sole
      assert_equal 'tester', log.actor_name
      assert_equal({ 'label' => 'サークル', 'before' => '前からのサークル', 'after' => '前からのサークル/登録済みのサークル/東方スペルバブル' }, log.changed_fields['circles'])
      assert_equal 'create', ChangeLog.where(resource_key: 'circle', record_id: created.id).sole.event
    end

    test 'leaves the artists that already have the circle, without a log' do
      result = add(ids: [@old.id])

      assert_equal [1, 1], [result.added_count, result.unchanged_count]
      assert_equal [@old], @linked.reload.circles.to_a
      assert_equal [@plain.id], ChangeLog.where(resource_key: 'display_artist').pluck(:record_id)
    end

    test 'refuses no artists, no circles, an unknown circle and a name that already exists' do
      assert_no_difference [-> { Circle.count }, -> { DisplayArtistsCircle.count }, -> { ChangeLog.count }] do
        assert_match(/アーティストが選ばれていません/, add(DisplayArtist.none, ids: [@old.id]).errors.sole)
        assert_match(/付けるサークルを/, add(ids: ['']).errors.sole)
        assert_match(/見つかりません/, add(ids: [SecureRandom.uuid], new_names: ['作られないサークル']).errors.sole)
        assert_match(/「前からの サークル」は、もうある「前からのサークル」と同じ名前です/, add(new_names: ['前からの サークル']).errors.sole)
      end
    end

    # 途中で失敗したら、先に付けた分も、作ったサークルも戻す
    test 'a failure on the way rolls everything back' do
      calls = 0
      original = ChangeLog.method(:record_update!)
      fail_second = lambda do |**options|
        calls += 1
        raise ActiveRecord::RecordNotUnique, 'conflict' if calls == 2

        original.call(**options)
      end

      assert_no_difference [-> { Circle.count }, -> { DisplayArtistsCircle.count }, -> { ChangeLog.count }] do
        with_stubbed_class_method(ChangeLog, :record_update!, fail_second) { @result = add(new_names: ['残らないサークル']) }
      end

      assert_equal 2, calls
      assert_equal [CircleSelection::CONFLICT_MESSAGE], @result.errors
    end

    private

    def add(artists = DisplayArtist.where(id: [@plain, @linked]), ids: [], new_names: [])
      BulkDisplayArtistCircles.new(artists, actor_name: 'tester').add(ids:, new_names:)
    end

    def with_stubbed_class_method(klass, method_name, replacement)
      original = klass.method(method_name)
      klass.define_singleton_method(method_name, &replacement)
      yield
    ensure
      klass.define_singleton_method(method_name) do |*args, **kwargs, &block|
        original.call(*args, **kwargs, &block)
      end
    end
  end
end
