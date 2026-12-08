# frozen_string_literal: true

# リトライ処理を共通化するためのconcern
module Retryable
  extend ActiveSupport::Concern

  # 読み取りの途中でページが移動・再描画され、対象の要素や実行環境が使えなくなったときのエラー。
  # Ferrum は原因ごとに別のクラスを上げるが、どれもページを開き直せば読める。
  # browser.css などの途中でページが移動しても Ferrum は読み直さないので、ブラウザを読む処理は開くところから再試行する
  STALE_PAGE_ERRORS = [
    Ferrum::NodeNotFoundError,
    Ferrum::NoExecutionContextError,
    Ferrum::ExecutionContextDestroyedError,
    Ferrum::ForeignObjectError
  ].freeze

  # リトライ可能なエラーのリスト（go_to! のタイムアウトは TimeoutError の子クラス）
  RETRYABLE_ERRORS = [
    Ferrum::TimeoutError,
    Ferrum::StatusError,
    *STALE_PAGE_ERRORS,
    Ferrum::DeadBrowserError
  ].freeze

  class_methods do
    # リトライ処理を含むブロックを実行
    # @param max_retries [Integer] 最大リトライ回数（デフォルト: 3）
    # @param errors [Array<Class>] リトライ対象のエラークラス
    # @param on_retry [Proc] リトライ時に実行する処理
    # @param base_delay [Float] バックオフの基準待機秒数（デフォルト: 0.5）
    # @param max_delay [Float] バックオフの最大待機秒数（デフォルト: 8.0）
    # @param jitter [Float] 待機秒数に加える揺らぎの比率（デフォルト: 0.5）
    def with_retry(max_retries: 3, errors: RETRYABLE_ERRORS, on_retry: nil, base_delay: 0.5, max_delay: 8.0, jitter: 0.5)
      retry_count = 0
      begin
        yield
      rescue *errors => e
        retry_count += 1
        if retry_count > max_retries
          Rails.logger.error("Max retries (#{max_retries}) exceeded: #{e.message}")
          raise
        end

        Rails.logger.warn("Retry #{retry_count}/#{max_retries} due to #{e.class}: #{e.message}")
        on_retry&.call(e, retry_count)
        delay = [base_delay * (2**(retry_count - 1)), max_delay].min
        sleep(delay + (rand * jitter * delay))
        retry
      end
    end
  end

  # インスタンスメソッドとしても使えるように
  def with_retry(max_retries: 3, errors: RETRYABLE_ERRORS, on_retry: nil, base_delay: 0.5, max_delay: 8.0, jitter: 0.5, &)
    self.class.with_retry(max_retries:, errors:, on_retry:, base_delay:, max_delay:, jitter:, &)
  end
end
