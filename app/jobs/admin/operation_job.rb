# frozen_string_literal: true

module Admin
  class OperationJob < ApplicationJob
    queue_as :admin_operations

    def perform(resource_key:, operation_key:, record_id:, params:, actor_name: nil)
      resource = ResourceRegistry.fetch(resource_key)
      operation = resource.operations.find { |item| item.key == operation_key } ||
                  raise(ArgumentError, '指定されたアクションは見つかりません。')
      record = resource.model.find(record_id) if record_id.present?
      progress_id = params[:operation_progress_id] || params['operation_progress_id']
      actor = OperationLogContext.actor_name(actor_name)
      params_summary = OperationLogContext.params_summary(params)
      target_scope = record.present? ? 'record' : 'all'

      Rails.logger.info(
        "Admin::OperationJob started resource=#{resource.key} operation=#{operation.key} " \
        "record_id=#{record_id.presence || '-'} progress_id=#{progress_id.presence || '-'} " \
        "target_scope=#{target_scope} actor=#{actor} #{params_summary}"
      )

      OperationRunner.new(
        resource:,
        operation:,
        record:,
        params: params.with_indifferent_access,
        # 一覧の条件で対象を絞る操作はリクエストの中で動かすので（ResourceRegistryBuilder）、ジョブは全件を渡す
        scope: resource.model.all,
        actor_name: actor
      ).run

      Rails.logger.info(
        "Admin::OperationJob completed resource=#{resource.key} operation=#{operation.key} " \
        "record_id=#{record_id.presence || '-'} progress_id=#{progress_id.presence || '-'} " \
        "target_scope=#{target_scope} actor=#{actor} #{params_summary}"
      )
    rescue StandardError => e
      OperationProgress.fail!(params[:operation_progress_id] || params['operation_progress_id'], message: e.message) if params.is_a?(Hash)
      Rails.logger.error(e.full_message)
      raise
    end
  end
end
