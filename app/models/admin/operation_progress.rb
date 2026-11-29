# frozen_string_literal: true

module Admin
  class OperationProgress
    CACHE_TTL = 2.hours
    ID_FORMAT = /\A[0-9a-f-]{36}\z/
    ACTIVE_STATES = %w[queued running].freeze
    # partial は「最後まで回ったが、一部の件が失敗した」。打ち切り（連続失敗で止めた）は failed に入れる
    FINISHED_STATES = %w[completed partial failed].freeze
    SUCCEEDED_STATES = %w[completed partial].freeze
    # 実行記録を残す期間。操作ごとの最新 1 行は、期間を過ぎても「前回の結果」として残す
    RETENTION = 90.days
    FAILURE_SAMPLE_LIMIT = 20
    FAILURE_MESSAGE_LIMIT = 200
    # 実行記録の行に書く列（result は merge_result! だけが、行ロックを取って書く）
    RECORD_COLUMNS = %i[state percentage status label detail current total finished_at].freeze

    class Record < ApplicationRecord
      self.table_name = 'admin_operation_progresses'
    end

    class << self
      def valid_id?(id)
        id.to_s.match?(ID_FORMAT)
      end

      def known?(id)
        return false unless valid_id?(id)

        Rails.cache.exist?(cache_key(id)) || memory_store.key?(id) || Record.exists?(id:)
      end

      def unknown_payload
        payload(
          state: 'unknown',
          percentage: 0,
          status: '状態不明',
          label: '処理状態を取得できません',
          detail: '処理状態が見つかりません。再実行するか、画面を再読み込みしてください。'
        )
      end

      # operation_key は「何の実行か」（単発の操作は "resource:operation"、フローは "workflow:key"）。
      # 前回の結果を引くための鍵なので、一度付けたら後の書き込みで消さない
      def start!(id, label:, operation_key: nil)
        return unless valid_id?(id)

        write(id, payload(state: 'running', percentage: 0, status: '開始待ち', label:, detail: nil).merge(operation_key:))
      end

      def enqueue!(id, label:, operation_key: nil)
        return unless valid_id?(id)

        write(id, payload(state: 'queued', percentage: 0, status: '待機中', label:, detail: nil).merge(operation_key:))
      end

      # failure_summary は ParallelProcessor::FailureTracker の集計。表示用の値とは別に実行記録へ足し込む
      def update!(id, **attributes)
        return unless valid_id?(id)

        failure_summary = attributes.delete(:failure_summary)
        record_failures!(id, failure_summary) if failure_summary
        return if attributes.empty?

        changes = normalize(attributes)
        # DB には渡された列だけを書く。全体更新では並列のレーンが同じ親の行に書くので、読んだあとにもう片方のレーンが
        # 書いた手順の記録（detail）を、読んだときの古い値で戻さない
        write(id, read(id).merge(changes).merge(updated_at: Time.current.iso8601), columns: changes.keys)
      end

      # 件単位の失敗があれば一部失敗、連続失敗で打ち切っていれば失敗として終える
      def complete!(id, label:, detail: nil, result: {})
        return unless valid_id?(id)

        merge_result!(id) { |current| current.merge(result.deep_stringify_keys) } if result.present?
        state, status = finished_state(Record.find_by(id:)&.result || {})
        update!(id, state:, percentage: 100, status:, label:, detail:, finished_at: Time.current.iso8601)
      end

      def fail!(id, message:)
        return unless valid_id?(id)

        update!(
          id,
          state: 'failed',
          status: 'エラー',
          label: '処理中にエラーが発生しました',
          detail: ErrorMessage.user_facing(message),
          finished_at: Time.current.iso8601
        )
      end

      # 1 つの操作の中で並列処理が何回か走ることがあるため、上書きせずに合算する
      def record_failures!(id, summary)
        failed_count = summary[:failed_count].to_i
        stopped = summary[:stopped] == true
        return unless failed_count.positive? || stopped

        merge_result!(id) do |result|
          result.merge(
            'failed_count' => result['failed_count'].to_i + failed_count,
            'stopped' => result['stopped'] == true || stopped,
            'failures' => (Array(result['failures']) + failure_samples(summary[:failures])).first(FAILURE_SAMPLE_LIMIT)
          )
        end
      end

      # result は並列に走るレーンが同じ行へ書き込むので、行ロックを取って読み直してから書く。
      # write は result に触らない（古い値で上書きしないため）
      def merge_result!(id)
        return unless valid_id?(id)

        record = Record.find_by(id:)
        return unless record

        record.with_lock { record.update!(result: yield(record.result.to_h)) }
      end

      def read(id)
        return payload(state: 'pending', percentage: 0, status: '待機中', label: '処理を開始しています...', detail: nil) unless valid_id?(id)

        record = Record.find_by(id:)
        return record_payload(record) if record

        Rails.cache.read(cache_key(id)) || memory_store[id] || payload(state: 'pending', percentage: 0, status: '待機中', label: '処理を開始しています...', detail: nil)
      end

      # 複数の progress_id をまとめて取得する。呼び出し元がループで read(id) を
      # 繰り返すと id ごとに SELECT が発生し N+1 になるため、事前に一括取得する。
      def read_many(ids)
        ids = Array(ids).compact.uniq
        return {} if ids.blank?

        records_by_id = Record.where(id: ids.select { |id| valid_id?(id) }).index_by(&:id)
        ids.index_with { |id| records_by_id[id] ? record_payload(records_by_id[id]) : read(id) }
      end

      def prune_older_than!(time)
        latest_ids = Record.where.not(operation_key: nil).select('DISTINCT ON (operation_key) id').order(:operation_key, created_at: :desc)
        expired_ids = Record.where(updated_at: ...time).where.not(id: latest_ids).pluck(:id)
        deleted_count = Record.where(id: expired_ids).delete_all
        expired_ids.each { |id| Rails.cache.delete(cache_key(id)) }
        memory_store.delete_if { |_id, data| Time.iso8601(data.fetch(:updated_at)) < time }
        deleted_count
      end

      private

      # columns は DB に書く列（まだ行がなければ全部の列を書く）
      def write(id, data, columns: RECORD_COLUMNS)
        memory_store[id] = data
        record = Record.find_or_initialize_by(id:)
        record.assign_attributes(data.slice(*(record.new_record? ? RECORD_COLUMNS : RECORD_COLUMNS & columns)))
        record.operation_key = data[:operation_key] if data[:operation_key].present?
        record.save!
        Rails.cache.write(cache_key(id), data, expires_in: CACHE_TTL)
      end

      def memory_store
        @memory_store ||= {}
      end

      def cache_key(id)
        "admin:operation_progress:#{id}"
      end

      def payload(state:, percentage:, status:, label:, detail:)
        {
          state:,
          percentage: percentage.to_i.clamp(0, 100),
          status:,
          label:,
          detail:,
          current: nil,
          total: nil,
          finished_at: nil,
          result: {},
          updated_at: Time.current.iso8601
        }
      end

      def record_payload(record)
        {
          state: record.state,
          percentage: record.percentage.to_i.clamp(0, 100),
          status: record.status,
          label: record.label,
          detail: record.detail,
          current: record.current,
          total: record.total,
          operation_key: record.operation_key,
          finished_at: record.finished_at&.iso8601,
          result: record.result.to_h,
          updated_at: record.updated_at.iso8601
        }
      end

      def finished_state(result)
        return %w[failed 打ち切り] if result['stopped'] == true
        return %w[partial 一部失敗] if result['failed_count'].to_i.positive?

        %w[completed 完了]
      end

      def failure_samples(failures)
        Array(failures).first(FAILURE_SAMPLE_LIMIT).map do |failure|
          { 'record' => failure[:record].to_s, 'error' => failure[:error].to_s.truncate(FAILURE_MESSAGE_LIMIT) }
        end
      end

      def normalize(attributes)
        attributes.compact.tap do |normalized|
          normalized[:percentage] = normalized[:percentage].to_i.clamp(0, 100) if normalized.key?(:percentage)
        end
      end
    end
  end
end
