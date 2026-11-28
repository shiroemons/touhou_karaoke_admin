class CirclePolicy < ApplicationPolicy
  def index?
    true
  end

  def show?
    true
  end

  def create?
    true
  end

  def update?
    true
  end

  def destroy?
    record.deletion_candidate?
  end

  class Scope < Scope
    def resolve
      scope.all
    end
  end
end
