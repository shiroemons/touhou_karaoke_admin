require 'test_helper'

class DisplayArtistPolicyTest < ActiveSupport::TestCase
  Record = Struct.new(:songs)

  test "permits read and operation actions" do
    assert_policy_permits DisplayArtistPolicy.new(nil, Record.new([])), :index?, :show?, :update?, :act_on?
  end

  test "allows destroy only when no songs are attached" do
    assert DisplayArtistPolicy.new(nil, Record.new([])).destroy?
    assert_not DisplayArtistPolicy.new(nil, Record.new([Object.new])).destroy?
  end

  test "inherits create denial" do
    assert_policy_forbids DisplayArtistPolicy.new(nil, Record.new([])), :create?
  end

  test "scope resolves all records" do
    assert_scope_resolves_all DisplayArtistPolicy::Scope
  end
end
