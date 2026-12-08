require 'digest'

module Admin
  class BaseController < ApplicationController
    include Pundit::Authorization
    include ResourcePathHelper
    include DisplayPreferences

    AdminUser = Struct.new(:name, keyword_init: true)
    BASIC_AUTH_USERNAME_ENV = 'TOUHOU_KARAOKE_ADMIN_BASIC_AUTH_USERNAME'.freeze
    BASIC_AUTH_PASSWORD_ENV = 'TOUHOU_KARAOKE_ADMIN_BASIC_AUTH_PASSWORD'.freeze
    # 日本語は 1 文字 3 バイトで、暗号化と base64 でさらに増える。300 文字ならほかのセッションの値と合わせても 4KB に収まる
    FLASH_MESSAGE_LIMIT = 300

    layout 'admin_next'

    # iframe で読み込めるのは、埋め込みとプレビューの相手だけ（Admin::LinkPreview が src を組む相手）。
    # ほかの種類（スクリプトなど）は縛らない
    content_security_policy { |policy| policy.frame_src(*LinkPreview::FRAME_HOSTS.map { |host| "https://#{host}" }) }

    helper_method :current_user, :admin_update_status, :admin_metric_counter

    before_action :authenticate_admin
    before_action :reject_format_param

    rescue_from Pundit::NotAuthorizedError, with: :user_not_authorized
    rescue_from ActiveRecord::RecordNotFound, with: :record_not_found

    private

    def authenticate_admin
      return unless admin_basic_auth_enabled?

      authenticate_or_request_with_http_basic('Touhou Karaoke Admin') do |username, password|
        secure_compare(username, admin_basic_auth_username) &
          secure_compare(password, admin_basic_auth_password)
      end
    end

    # 管理画面は HTML（と、Accept ヘッダーで頼む原曲の候補の JSON）だけを返す。拡張子はルートで断っているが、
    # ?format=json のようなクエリでの指定は params[:format] に入り、明示の render が json のテンプレートを探して 500 になる
    def reject_format_param
      raise ActionController::RoutingError, 'Not Found' if params.key?(:format)
    end

    def admin_basic_auth_enabled?
      admin_basic_auth_username.present? && admin_basic_auth_password.present?
    end

    def admin_basic_auth_username
      ENV.fetch(BASIC_AUTH_USERNAME_ENV, nil)
    end

    def admin_basic_auth_password
      ENV.fetch(BASIC_AUTH_PASSWORD_ENV, nil)
    end

    def secure_compare(value, expected)
      ActiveSupport::SecurityUtils.secure_compare(
        Digest::SHA256.hexdigest(value.to_s),
        Digest::SHA256.hexdigest(expected.to_s)
      )
    end

    def current_user
      AdminUser.new(name: 'Anonymous user')
    end

    # メニューの印とホームで同じ値を使うため、1 リクエストに 1 回だけ読む
    def admin_update_status
      @admin_update_status ||= UpdateStatus.current
    end

    def admin_metric_counter
      @admin_metric_counter ||= Metrics::Counter.new
    end

    # 文字列だけを受ける値（検索語・ページ・操作名など）。q[x]=1 のような Hash や配列は、無いものとして扱う
    # （そのまま使うと、URL を作るときに UnfilteredParameters の 500 になり、検索窓には {"x" => "1"} と出る）
    def scalar_param(key)
      value = params[key]
      return nil if value.is_a?(Array) || value.is_a?(Hash) || value.is_a?(ActionController::Parameters)

      value
    end

    # flash は cookie のセッションに入る。打った語や TSV のエラーをそのまま入れると、長いときに上限（4KB）を超えて
    # 500 になるので、FLASH_MESSAGE_LIMIT で切ってから入れる
    def flash_text(message)
      message.to_s.truncate(FLASH_MESSAGE_LIMIT, omission: '…')
    end

    def user_not_authorized
      redirect_to admin_root_path, alert: I18n.t('admin.not_authorized')
    end

    def record_not_found
      redirect_to admin_root_path, alert: I18n.t('admin.not_found')
    end
  end
end
