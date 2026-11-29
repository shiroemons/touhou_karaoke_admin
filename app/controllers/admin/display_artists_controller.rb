module Admin
  class DisplayArtistsController < ResourcesController
    self.resource_key = :display_artist

    # NOTE: intentionally a distinct callback name (not `:set_record`). Redeclaring
    # `before_action :set_record, only: ...` here would replace ResourcesController's
    # existing `set_record` callback (Rails callback chains key on the method symbol),
    # silently dropping `show`/`edit`/`update`/etc. from its `only:` list.
    before_action :set_record_for_circles, only: :circles

    # サークルを付け替える。登録済みは circles[ids][]、その場で足す新しいサークルは circles[new_names][] で受ける。
    # 全部外すときも circles[ids][] の空の値（番兵）が必ず来る。circles が来ない壊れた要求は 400 にして、全部外す事故を防ぐ。
    # 名前を「/」でつないで受けると、名前に「/」が入ったときに割れ、開いている間に名前が変わるとずれるので、ID で受ける
    def circles
      authorize @record, :update?
      input = params.expect(circles: [{ ids: [], new_names: [] }])
      # 新しい名前だけの要求で、今のサークルを全部外さない（フォームは番兵で ids を必ず送る）
      raise ActionController::ParameterMissing, 'circles[ids]' unless input.key?(:ids)

      new_names = Array(input[:new_names]).map { |name| name.to_s.squish }.compact_blank
      authorize Circle, :create? if new_names.any?

      result = DisplayArtistCircles.new(@record, actor_name: current_user.name).replace(ids: input[:ids], new_names:)
      if result.ok?
        redirect_to admin_resource_path(@resource, @record), notice: circles_notice(result)
      else
        redirect_to admin_resource_path(@resource, @record), alert: flash_text(result.errors.join("\n"))
      end
    end

    private

    def set_record_for_circles
      set_record
    end

    def circles_notice(result)
      return '変更はありませんでした。' unless result.changed
      return 'サークルを更新しました。' if result.created_names.empty?

      flash_text("サークルを更新しました（新しく作ったサークル：#{result.created_names.join('、')}）。")
    end
  end
end
