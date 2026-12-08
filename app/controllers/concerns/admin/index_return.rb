# frozen_string_literal: true

module Admin
  # 詳細・編集・削除のあと「一覧へ戻る」で、来たときの検索・絞り込み・並び・ページに戻す。
  # 一覧のクエリ文字列をリソースごとに session に残す。session は cookie に入るので、1 つ 512 バイトまで、
  # 直近 3 リソースまでにする（512 バイトを超えた条件は残さず、戻り先は条件なしの一覧になる）
  module IndexReturn
    extend ActiveSupport::Concern

    MAX_BYTES = 512
    MAX_RESOURCES = 3

    included do
      helper_method :admin_index_return_path, :admin_record_anchor
    end

    private

    def remember_index_query(resource)
      key = resource.key.to_s
      stored = (session[:admin_index] || {}).except(key)
      query = request.query_parameters.to_query
      stored[key] = query if query.present? && query.bytesize <= MAX_BYTES
      session[:admin_index] = stored.to_a.last(MAX_RESOURCES).to_h
    end

    # record を渡すと、一覧のその行へ戻す（Turbo が行へ動かしてフォーカスを当てる）。行が一覧から外れていれば、先頭が出る
    def admin_index_return_path(resource, record = nil)
      query = session.dig(:admin_index, resource.key.to_s)
      path = admin_resources_path(resource)
      path = "#{path}?#{query}" if query.present?
      record ? "#{path}##{admin_record_anchor(record)}" : path
    end

    # 一覧の行の id
    def admin_record_anchor(record)
      "record-#{record.id}"
    end

    # 残してある一覧の条件を引数の形で（一覧の条件で絞る操作の対象に使う）
    def stored_index_params(resource)
      Rack::Utils.parse_nested_query(session.dig(:admin_index, resource.key.to_s).to_s)
    end
  end
end
