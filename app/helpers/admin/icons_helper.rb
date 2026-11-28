module Admin
  module IconsHelper
    ICONS_PATH = Rails.root.join('node_modules/lucide-static/icons')
    ICON_TAGS = %w[svg path circle rect line polyline polygon].freeze
    ICON_ATTRIBUTES = %w[
      aria-hidden class cx cy d fill focusable height points r stroke stroke-linecap
      stroke-linejoin stroke-width viewBox width x x1 x2 y y1 y2 xmlns
    ].freeze

    # 一覧 1 ページで数十回呼ばれ、そのたびにファイル読み込みと sanitize をすると描画時間の大半を占めるため、
    # アイコン名とクラスの組ごとに sanitize 済みの文字列を使い回す（lucide-static の SVG は実行中に変わらない）。
    ICON_CACHE = Concurrent::Map.new

    # name は lucide-static のアイコン名（例: "pencil"）
    def admin_icon(name, **options)
      icon_name = name.to_s
      classes = ['admin-icon', options.delete(:class)].compact.join(' ')
      svg = ICON_CACHE.compute_if_absent([icon_name, classes]) { build_admin_icon(icon_name, classes) || :missing }
      svg.html_safe unless svg == :missing # rubocop:disable Rails/OutputSafety
    end

    private

    def build_admin_icon(icon_name, classes)
      path = ICONS_PATH.join("#{icon_name}.svg")
      return unless path.file?

      svg = path.read
      svg = svg.sub(/<svg\b[^>]*>/) do |tag|
        tag = if tag.include?('class="')
                tag.sub(/class="([^"]*)"/, %(class="\\1 #{classes}"))
              else
                tag.sub('<svg', %(<svg class="#{classes}"))
              end
        tag = tag.sub('<svg', '<svg aria-hidden="true" focusable="false"') unless tag.include?('aria-hidden=')
        tag
      end

      sanitize(
        svg,
        tags: ICON_TAGS,
        attributes: ICON_ATTRIBUTES
      ).to_str.freeze
    end
  end
end
