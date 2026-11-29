require 'test_helper'

class CirclePolicyTest < ActiveSupport::TestCase
  test "permits base actions" do
    assert_policy_permits CirclePolicy.new(nil, Object.new), :index?, :show?, :create?, :update?, :act_on?
  end

  test 'permits destroying circles without artists or songs' do
    circle = Circle.create!(name: '削除可能サークル')

    assert CirclePolicy.new(nil, circle).destroy?
  end

  test 'forbids destroying circles with artists or songs' do
    circle = Circle.create!(name: '削除不可サークル')
    circle.display_artists << create_display_artist

    assert_not CirclePolicy.new(nil, circle).destroy?
  end

  test "scope resolves all records" do
    assert_scope_resolves_all CirclePolicy::Scope
  end
end
