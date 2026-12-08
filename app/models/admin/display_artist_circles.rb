# frozen_string_literal: true

module Admin
  # アーティストのサークルを付け替える。選んだサークルの確かめ方は CircleSelection を参照。
  #
  # - 新しいサークルは保存のときに作り、付け替え・履歴と同じトランザクションに入れる（閉じたり失敗したりしても、空のサークルを残さない）
  # - 履歴：作ったサークルには「作成」、アーティストには前後のサークル名と「新しく作ったサークル」
  # - 同時に保存されたとき：アーティストを押さえてから今のサークルを読むので、履歴の「前」はずれない。
  #   選んだサークルが保存の直前に消された（空のサークルの削除など）ときや、ほかの保存と重なったときは、全部戻して開き直してもらう
  class DisplayArtistCircles
    Result = Data.define(:errors, :changed, :created_names) do
      def ok? = errors.empty?
    end

    def initialize(artist, actor_name:)
      @artist = artist
      @actor_name = actor_name
    end

    def replace(ids:, new_names:)
      selection = CircleSelection.new(ids:, new_names:)
      return Result.new(errors: selection.errors, changed: false, created_names: []) if selection.errors.any?

      save(selection)
    rescue *CircleSelection::SAVE_ERRORS => e
      Result.new(errors: CircleSelection.messages_for(e), changed: false, created_names: [])
    end

    # サークルがまだなければ付けて、付けたかを返す。押さえてから確かめるので、対象を読んだあとに手で付けたサークルには足さない
    def link_if_empty(circle)
      add([circle], only_empty: true)
    rescue ActiveRecord::InvalidForeignKey
      # 対象を読んだあとに、サークルが消された。1 組ずつ付けるので、残りは続ける
      false
    end

    # まだ付いていないサークルだけを足して、足したかを返す。いまのサークルは外さない
    def add(circles, created: [], only_empty: false)
      DisplayArtist.transaction do
        artist.lock!
        before = artist.circles.to_a
        missing = circles - before
        next false if missing.empty? || (only_empty && before.any?)

        artist.circles << missing
        record_change(before, before + missing, created:)
        true
      end
    rescue ActiveRecord::RecordNotFound
      # 対象を読んだあとに、アーティストが消された
      false
    end

    private

    attr_reader :artist, :actor_name

    def save(selection)
      DisplayArtist.transaction do
        # 2 つのタブで保存したとき、あとの保存が前の保存の結果を「前」として残すよう、押さえてから読む（lock! は読み直す）
        artist.lock!
        before = artist.circles.to_a
        next Result.new(errors: [], changed: false, created_names: []) if selection.new_names.empty? && before.map(&:id).sort == selection.existing.map(&:id).sort

        created = selection.create_new!(actor_name:)
        artist.circles = selection.existing + created
        record_change(before, selection.existing + created, created:)
        Result.new(errors: [], changed: true, created_names: created.map(&:name))
      end
    end

    # サークルの付け替えは本体の列を変えないので、前後の名前を明示して残す
    def record_change(before, after, created: [])
      fields = { 'circles' => { label: 'サークル', before: names(before), after: names(after) } }
      fields['created_circles'] = { label: '新しく作ったサークル', before: nil, after: names(created) } if created.any?
      ChangeLog.record_update!(resource: ResourceRegistry.fetch(:display_artist), record: artist, actor_name:, extra_changed_fields: fields)
    end

    def names(circles)
      circles.map(&:name).join('/').presence
    end
  end
end
