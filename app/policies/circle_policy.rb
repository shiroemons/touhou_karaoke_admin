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

  # 一覧の「操作」（空のサークルを削除）
  def act_on?
    true
  end

  class Scope < Scope
    def resolve
      scope.all
    end
  end
end
