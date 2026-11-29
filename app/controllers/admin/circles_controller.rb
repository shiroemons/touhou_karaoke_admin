module Admin
  class CirclesController < ResourcesController
    self.resource_key = :circle

    # アーティストの詳細のサークルピッカーの候補。「新規」を付けるかは、作れるか（create?）も含めてサーバーで決める。
    # near はアーティスト名（検索語が空のとき、名前が近いサークルを先に出す）
    def options
      authorize Circle, :index?

      render json: CircleOptions.new(scalar_param(:q), allow_create: policy(Circle).create?, near: scalar_param(:near)).to_a
    end
  end
end
