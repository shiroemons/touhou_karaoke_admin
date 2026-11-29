# frozen_string_literal: true

module Admin
  # アーティストのサークルを付け替える。登録済みのサークルは ID で、その場で足す新しいサークルは名前で受ける。
  #
  # - 新しいサークルは保存のときに作り、付け替え・履歴と同じトランザクションに入れる（閉じたり失敗したりしても、空のサークルを残さない）
  # - 同じ名前（Circle.same_name_key が一致）のサークルがあれば作らずに断る。候補から選び直してもらう
  # - 見つからない ID が 1 つでもあれば、何も変えずに断る（開いている間に消された、など）
  # - 履歴：作ったサークルには「作成」、アーティストには前後のサークル名と「新しく作ったサークル」
  class DisplayArtistCircles
    Result = Data.define(:errors, :changed, :created_names) do
      def ok? = errors.empty?
    end

    def initialize(artist, actor_name:)
      @artist = artist
      @actor_name = actor_name
    end

    def replace(ids:, new_names:)
      ids = Array(ids).map(&:to_s).compact_blank.uniq
      new_names = Array(new_names).map { |name| name.to_s.squish }.compact_blank.uniq { |name| Circle.same_name_key(name) }

      circles_by_id = Circle.where(id: ids).index_by { |circle| circle.id.to_s }
      errors = id_errors(ids, circles_by_id) + new_name_errors(new_names)
      return Result.new(errors:, changed: false, created_names: []) if errors.any?

      existing = circles_by_id.values_at(*ids)
      before = artist.circles.to_a
      return Result.new(errors: [], changed: false, created_names: []) if new_names.empty? && before.map(&:id).sort == existing.map(&:id).sort

      created = save(before, existing, new_names)
      Result.new(errors: [], changed: true, created_names: created.map(&:name))
    rescue ActiveRecord::RecordNotUnique
      Result.new(errors: ['同じ名前のサークルが同時に作られました。開き直して、候補から選んでください。'], changed: false, created_names: [])
    rescue ActiveRecord::RecordInvalid => e
      Result.new(errors: e.record.errors.full_messages.presence || ['サークルを保存できませんでした。'], changed: false, created_names: [])
    end

    private

    attr_reader :artist, :actor_name

    def id_errors(ids, circles_by_id)
      return [] if (ids - circles_by_id.keys).empty?

      ['選んだサークルが見つかりません（消された可能性があります）。開き直してください。']
    end

    def new_name_errors(new_names)
      new_names.filter_map do |name|
        next "サークル名は#{Circle::NAME_MAX_LENGTH}文字以内にしてください: #{name.truncate(40)}" if name.length > Circle::NAME_MAX_LENGTH

        same = Circle.find_same_name(name)
        "「#{name}」は、もうある「#{same.name}」と同じ名前です。候補から選んでください。" if same
      end
    end

    def save(before, existing, new_names)
      DisplayArtist.transaction do
        created = new_names.map { |name| Circle.create!(name:) }
        created.each { |circle| ChangeLog.record_create!(resource: circle_resource, record: circle, actor_name:) }
        artist.circles = existing + created
        ChangeLog.record_update!(resource: artist_resource, record: artist, actor_name:, extra_changed_fields: changed_fields(before, existing + created, created))
        created
      end
    end

    # サークルの付け替えは本体の列を変えないので、前後の名前を明示して残す
    def changed_fields(before, after, created)
      fields = { 'circles' => { label: 'サークル', before: names(before), after: names(after) } }
      fields['created_circles'] = { label: '新しく作ったサークル', before: nil, after: names(created) } if created.any?
      fields
    end

    def names(circles)
      circles.map(&:name).join('/').presence
    end

    def artist_resource
      ResourceRegistry.fetch(:display_artist)
    end

    def circle_resource
      ResourceRegistry.fetch(:circle)
    end
  end
end
