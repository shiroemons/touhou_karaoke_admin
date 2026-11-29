module Admin
  class DisplayArtistsController < ResourcesController
    self.resource_key = :display_artist

    # NOTE: intentionally a distinct callback name (not `:set_record`). Redeclaring
    # `before_action :set_record, only: ...` here would replace ResourcesController's
    # existing `set_record` callback (Rails callback chains key on the method symbol),
    # silently dropping `show`/`edit`/`update`/etc. from its `only:` list.
    before_action :set_record_for_circles, only: :circles

    # サークルを「/」区切りの名前で書き換える（空なら全部外す）。1 つでも見つからなければ何も変えない
    def circles
      authorize @record, :update?

      names = params[:circles].to_s.split('/').map(&:strip).compact_blank.uniq
      found = Circle.where(name: names).index_by(&:name)
      missing = names - found.keys

      if missing.present?
        redirect_to admin_resource_path(@resource, @record), alert: flash_text("サークルが見つかりません: #{missing.join('、')}")
      else
        new_circles = found.values_at(*names)
        changed = @record.circles.map(&:name).sort != new_circles.map(&:name).sort
        update_circles(new_circles) if changed
        redirect_to admin_resource_path(@resource, @record), notice: changed ? 'サークルを更新しました。' : '変更はありませんでした。'
      end
    end

    private

    def set_record_for_circles
      set_record
    end

    # サークルの付け替えは本体の列を変えないので、変更履歴には前後の名前を明示して残す
    # 付け替えと履歴は 1 つのトランザクションに入れる（履歴が残らない付け替えを作らない）
    def update_circles(new_circles)
      before_names = @record.circles.map(&:name)
      DisplayArtist.transaction do
        @record.circles = new_circles
        ChangeLog.record_update!(
          resource: @resource, record: @record, actor_name: current_user.name,
          extra_changed_fields: { 'circles' => { label: 'サークル', before: before_names.join('/').presence, after: new_circles.map(&:name).join('/').presence } }
        )
      end
    end
  end
end
