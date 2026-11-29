# frozen_string_literal: true

module Admin
  # レーン（うたスキ・JOYSOUND・DAM）1 回分の結果を組み立てる。
  # 配信曲の追加・更新・削除はレーンの種別に絞って数える（WorkflowDefinition::LANE_KARAOKE_TYPES）
  class WorkflowLaneSummary
    def initialize(lane_key, started_at: Time.current)
      @lane_key = lane_key
      @karaoke_type = WorkflowDefinition::LANE_KARAOKE_TYPES[lane_key]
      @started_at = started_at
      @songs_before = NPlusOneDetection.pause { songs&.count }
      @failed_steps = []
    end

    # 手順の結果を足す。failed_count は件単位の失敗、stopped は連続失敗による打ち切り
    def add_step(key:, label:, failed_count:, stopped:)
      return unless failed_count.positive? || stopped

      @failed_steps << { 'key' => key, 'label' => label, 'failed_count' => failed_count, 'stopped' => stopped }
    end

    def to_h(error: nil)
      {
        'state' => state(error),
        'started_at' => started_at.iso8601,
        'finished_at' => Time.current.iso8601,
        'failed_count' => failed_steps.sum { |step| step['failed_count'] },
        'failed_steps' => failed_steps,
        'error' => error && ErrorMessage.user_facing(error.message)
      }.merge(song_changes)
    end

    private

    attr_reader :lane_key, :karaoke_type, :started_at, :songs_before, :failed_steps

    def state(error)
      return 'failed' if error || failed_steps.any? { |step| step['stopped'] }
      return 'partial' if failed_steps.any?

      'completed'
    end

    # レーンごとに 1 回ずつ数える独立した集計なので、同じ形のクエリが種別違いで並んでも N+1 として扱わない
    def song_changes
      return {} unless songs

      NPlusOneDetection.pause do
        created = songs.where(created_at: started_at..).count
        updated = songs.where(updated_at: started_at..).where(created_at: ...started_at).count
        deleted = [songs_before + created - songs.count, 0].max
        { 'created_count' => created, 'updated_count' => updated, 'deleted_count' => deleted }
      end
    end

    def songs
      Song.where(karaoke_type:) if karaoke_type
    end
  end
end
