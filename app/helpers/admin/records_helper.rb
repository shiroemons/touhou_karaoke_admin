# frozen_string_literal: true

module Admin
  # 一覧・詳細の表示部品
  module RecordsHelper
    LIST_FRAME = 'admin-results'
    LIST_FORM = 'admin-search'
    # 編集のダイアログ（admin/ui/_edit_dialog）の中の枠。編集ボタンはこの枠に編集ページを読み込ませる
    EDIT_DIALOG_FRAME = 'admin-edit-dialog-frame'
    # 一覧で選んだ行を送るフォームと、その中のエラーの置き場（admin/records/bulk）。行のチェックは枠の中にあるので、form 属性でフォームにつなぐ
    BULK_FORM = 'admin-bulk'
    BULK_ERROR = 'admin-bulk-error'
    PRIORITY_CLASSES = { primary: nil, secondary: 'hidden md:table-cell', wide: 'hidden xl:table-cell' }.freeze
    # 配信曲の「外部」列: 列 => [短い名前, 読み上げる名前]
    SONG_SERVICES = {
      youtube_url: %w[YT YouTube], nicovideo_url: %w[ニコ ニコニコ動画], apple_music_url: ['Apple', 'Apple Music'],
      youtube_music_url: ['YTM', 'YouTube Music'], spotify_url: %w[Spotify Spotify], line_music_url: ['LINE', 'LINE MUSIC']
    }.freeze

    # 見た目は短い記号（「+2」「—」「D」など）、読み上げは文で。役割のない span の aria-label は読み上げソフトに届かないので、
    # 記号は読み上げから外し、文は画面の外に置く
    def admin_abbr(visible, spoken)
      safe_join([tag.span(visible, aria: { hidden: true }), tag.span(spoken, class: 'sr-only')])
    end

    # 登録済みの印「✓ 登録済み」を、包む要素ごと返す。✓ だけでは意味が伝わらないので文字を添える（未登録は小さなバッジ）。
    # 包む要素は inline-flex にする（svg は block なので、まとめないと ✓ だけが 1 行になる）。
    # 行き先を渡すと一覧のセル用のリンクにし、リンク自身を包む要素にする（中の span を inline-flex にすると、
    # リンクの下線が文字に届かない）。セルはリンクだけなので、行き先（配信曲・アーティスト）を読み上げに添える
    REGISTERED_MARK_CLASS = 'inline-flex items-center gap-1 whitespace-nowrap'
    private_constant :REGISTERED_MARK_CLASS

    def admin_registered_mark(path = nil, destination: nil)
      parts = [admin_icon('check'), '登録済み']
      return tag.span(safe_join(parts), class: REGISTERED_MARK_CLASS) unless path

      raise ArgumentError, 'a link to the registered record needs its destination' if destination.blank?

      parts << tag.span("（#{destination}を見る）", class: 'sr-only')
      link_to safe_join(parts), path, class: ['row-action link', REGISTERED_MARK_CLASS], data: { admin_registered: true }
    end

    # 列幅は、種類（Admin::ListBuilder::COLUMN_WIDTHS）ごとの部品 col-* が決める（components.css）
    def admin_list_column_class(column)
      [PRIORITY_CLASSES.fetch(column.priority), ("col-#{column.width}" if column.width), ('text-end' if column.align == :end)].compact.join(' ')
    end

    # 一覧の条件を 1 か所変えるボタン。結果の枠だけを読み直し、履歴に積む（戻るで前の条件に戻れる）。
    # 検索窓に打ちかけの語は、押したときに引数へ入れ直す（search-input#syncQuery）。検索語を外すボタンは keep_query: false。
    # options のうち label・pressed（aria-pressed）・keep_query・history（"replace" で履歴に積まない）はここで使い、残りはボタンの属性になる
    def admin_list_button(resource, params, **options, &)
      label, pressed = options.extract!(:label, :pressed).values_at(:label, :pressed)
      skip_query = options.delete(:keep_query) == false
      turbo_action = options.delete(:history) || 'advance'
      form_options = { data: { turbo_frame: LIST_FRAME, turbo_action:, search_input_skip: (true if skip_query) }.compact }
      options[:aria] = { pressed: (pressed.to_s unless pressed.nil?) }.compact.merge(options[:aria] || {})
      path = admin_resources_path(resource)
      html_options = options.merge(method: :get, params:, form: form_options)
      # button_to はブロックがあると、1 つ目の引数を行き先として読む
      block_given? ? button_to(path, html_options, &) : button_to(label, path, html_options)
    end

    # 詳細ページの編集ボタン。押すと編集のダイアログで開く（ページを移らないので、見ていた場所を見失わない）。
    # 行き先は編集ページのままにする（新しいタブで開く・JS が動かないときは、編集ページとして開く）。
    # 権限（policy(record).update?）は呼ぶ側で確かめる（ボタンを包む要素ごと出し分けるため）。
    # 文言はリソースの定義（edit_label）から作る（開いたダイアログの見出しと同じ文言にする）
    def admin_edit_link(resource, record)
      link_to safe_join([admin_icon('pencil'), resource.edit_button_label]), edit_admin_resource_path(resource, record),
              class: 'btn btn-sm btn-plain', data: { turbo_frame: EDIT_DIALOG_FRAME, admin_edit_link: true }
    end

    # 「追加」のボタン。編集と同じダイアログで開き、保存したら開いていたページをその場で読み直す。
    # 権限（policy(resource.model).new?）は呼ぶ側で確かめる
    def admin_new_link(resource, label: '追加', **)
      link_to safe_join([admin_icon('plus'), label]), new_admin_resource_path(resource),
              data: { turbo_frame: EDIT_DIALOG_FRAME, admin_new_link: true }, **
    end

    def admin_list_link(label, resource, params, **)
      link_to label, admin_resources_path(resource, params), data: { turbo_frame: LIST_FRAME, turbo_action: 'advance' }, **
    end

    # 検索窓のフォームに、いまの条件（絞り込み・並べ替え）を持たせる。結果の枠の中に置き、枠と一緒に新しくなる
    def admin_hidden_fields(params, form:, prefix: nil)
      safe_join(params.map do |key, value|
        name = prefix ? "#{prefix}[#{key}]" : key.to_s
        value.is_a?(Hash) ? admin_hidden_fields(value, form:, prefix: name) : hidden_field_tag(name, value, form:, id: nil)
      end)
    end

    def admin_list_cell(column, record, resource)
      return render("admin/records/cells/#{column.cell}", record:, resource:) if column.cell

      value = record.public_send(column.key)
      case column.format
      when :date then admin_date(value)
      when :number then admin_number(value)
      else value.presence || tag.span(admin_abbr('—', 'なし'), class: 'text-muted')
      end
    end

    # 「2026-11-29」（日本時間の日付）。時刻はホバーと datetime 属性で
    def admin_date(time)
      return tag.span('—', class: 'text-muted') if time.blank?

      local = time.in_time_zone(UiHelper::TIME_ZONE)
      tag.time(local.to_date.iso8601, datetime: local.iso8601, title: l(local, format: '%Y-%m-%d %H:%M'), class: 'tabular-nums whitespace-nowrap')
    end
  end
end
