# frozen_string_literal: true

module Admin
  # 詳細・編集・削除のあと「一覧へ戻る」で、来たときの検索・絞り込み・並び・ページに戻す。
  # 一覧のクエリ文字列をリソースごとに session に残す。session は cookie に入るので、1 つ 512 バイトまで、
  # 直近 3 リソースまでにする（512 バイトを超えた条件は残さず、戻り先は条件なしの一覧になる）
  module IndexReturn
    extend ActiveSupport::Concern

    MAX_BYTES = 512
    MAX_RESOURCES = 3
    # 戻り先に残さない引数（旧画面の部分描画の指定）
    TRANSIENT_PARAMS = %w[partial].freeze

    included do
      helper_method :admin_index_return_path
    end

    private

    def remember_index_query(resource)
      key = resource.key.to_s
      stored = (session[:admin_index] || {}).except(key)
      query = request.query_parameters.except(*TRANSIENT_PARAMS).to_query
      stored[key] = query if query.present? && query.bytesize <= MAX_BYTES
      session[:admin_index] = stored.to_a.last(MAX_RESOURCES).to_h
    end

    def admin_index_return_path(resource)
      query = session.dig(:admin_index, resource.key.to_s)
      path = admin_resources_path(resource)
      query.present? ? "#{path}?#{query}" : path
    end

    # 残してある一覧の条件を引数の形で（一覧の条件で絞る操作の対象に使う）
    def stored_index_params(resource)
      Rack::Utils.parse_nested_query(session.dig(:admin_index, resource.key.to_s).to_s)
    end
  end
end
