# frozen_string_literal: true

module Admin
  # サークルピッカーで選んだサークル。登録済みのサークルは ID で、その場で足す新しいサークルは名前で受ける。
  #
  # - 同じ名前（Circle.same_name_key が一致）のサークルがあれば作らずに断る。候補から選び直してもらう
  # - 見つからない ID が 1 つでもあれば断る（開いている間に消された、など）
  # - 新しいサークルは create_new! で作る。付け替えと同じトランザクションの中で呼ぶ（失敗したとき、空のサークルを残さない）
  class CircleSelection
    NOT_FOUND_MESSAGE = '選んだサークルが見つかりません（消された可能性があります）。開き直してください。'
    CONFLICT_MESSAGE = 'ほかの保存と重なりました。開き直して、もう一度選んでください。'
    # 確かめたあと、保存するまでの間に、ほかの保存と重なったときの例外
    SAVE_ERRORS = [ActiveRecord::InvalidForeignKey, ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid].freeze

    def self.messages_for(error)
      case error
      when ActiveRecord::InvalidForeignKey then [NOT_FOUND_MESSAGE]
      when ActiveRecord::RecordNotUnique then [CONFLICT_MESSAGE]
      else error.record.errors.full_messages.presence || ['サークルを保存できませんでした。']
      end
    end

    attr_reader :new_names

    def initialize(ids:, new_names:)
      @ids = Array(ids).map(&:to_s).compact_blank.uniq
      @new_names = Array(new_names).map { |name| name.to_s.squish }.compact_blank.uniq { |name| Circle.same_name_key(name) }
    end

    def empty?
      ids.empty? && new_names.empty?
    end

    def errors
      @errors ||= (existing.size == ids.size ? [] : [NOT_FOUND_MESSAGE]) + new_name_errors
    end

    # 選んだ登録済みのサークル（選んだ順）
    def existing
      @existing ||= Circle.where(id: ids).index_by { |circle| circle.id.to_s }.values_at(*ids).compact
    end

    def create_new!(actor_name:)
      created = new_names.map { |name| Circle.create!(name:) }
      created.each { |circle| ChangeLog.record_create!(resource: ResourceRegistry.fetch(:circle), record: circle, actor_name:) }
    end

    private

    attr_reader :ids

    def new_name_errors
      new_names.filter_map do |name|
        next "サークル名は#{Circle::NAME_MAX_LENGTH}文字以内にしてください: #{name.truncate(40)}" if name.length > Circle::NAME_MAX_LENGTH

        same = Circle.find_same_name(name)
        "「#{name}」は、もうある「#{same.name}」と同じ名前です。候補から選んでください。" if same
      end
    end
  end
end
