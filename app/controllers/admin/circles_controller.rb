module Admin
  class CirclesController < ResourcesController
    self.resource_key = :circle

    # アーティストの詳細のサークルピッカーの候補。「新規」を付けるかは、作れるか（create?）も含めてサーバーで決める
    def options
      authorize Circle, :index?

      render json: CircleOptions.new(scalar_param(:q), allow_create: policy(Circle).create?).to_a
    end
  end
end
