# frozen_string_literal: true

module Admin
  # 一覧で選んだアーティスト全部に、同じサークルを足す。いま付いているサークルは外さない。
  # 途中で失敗したら全部戻す（どこまで付いたか分からない状態を残さない）
  class BulkDisplayArtistCircles
    Result = Data.define(:errors, :circle_names, :added_count, :unchanged_count) do
      def ok? = errors.empty?
    end

    def initialize(artists, actor_name:)
      @artists = artists.to_a
      @actor_name = actor_name
    end

    def add(ids:, new_names:)
      selection = CircleSelection.new(ids:, new_names:)
      errors = selection_errors(selection)
      return failure(errors) if errors.any?

      # 1 組ずつ押さえて確かめるのは本質的に逐次なので、N+1 検知の対象外にする
      NPlusOneDetection.pause { save(selection) }
    rescue *CircleSelection::SAVE_ERRORS => e
      failure(CircleSelection.messages_for(e))
    end

    private

    attr_reader :artists, :actor_name

    def selection_errors(selection)
      return ['アーティストが選ばれていません。一覧で選び直してください。'] if artists.empty?
      return ['付けるサークルを、候補から選んでください。'] if selection.empty?

      selection.errors
    end

    def save(selection)
      DisplayArtist.transaction do
        # 先に全員を ID の順で押さえてから、サークルを作る。詳細の付け替え（アーティスト → サークル）と順番が逆だったり、
        # 2 つの保存で押さえる順番が違ったりすると、互いに待ち合って片方が失敗する
        DisplayArtist.where(id: artists).order(:id).lock.pluck(:id)
        created = selection.create_new!(actor_name:)
        circles = selection.existing + created
        added_count = artists.count { |artist| DisplayArtistCircles.new(artist, actor_name:).add(circles, created:) }
        Result.new(errors: [], circle_names: circles.map(&:name), added_count:, unchanged_count: artists.size - added_count)
      end
    end

    def failure(errors)
      Result.new(errors:, circle_names: [], added_count: 0, unchanged_count: 0)
    end
  end
end
