# frozen_string_literal: true

module Admin
  # 管理画面の小さな表示部品。色は tone クラスに任せ、ここでは HTML の形だけを決める
  module UiHelper
    # 画面に出す時刻は日本時間（アプリの Time.zone は UTC のまま。表示のときに直す）
    TIME_ZONE = 'Asia/Tokyo'
    # 通知（トースト）の置き場の id（admin/ui/_toasts）。サーバーは turbo-stream で通知をここに足す
    TOAST_REGION = 'admin-toast-region'

    # 種別バッジ「● DAM」。点は飾りなので読み上げない
    def admin_kind_badge(karaoke_type)
      kind = Badges.kind(karaoke_type)
      tag.span(class: "kind-badge tone-#{kind.tone}", data: { admin_kind: kind.tone }) do
        safe_join([tag.span(class: 'kind-dot', aria: { hidden: true }), kind.label])
      end
    end

    # 状態ピル「✓ 完了」。note は「14日前」「3件」など、状態の横に添える注意書き
    def admin_status_badge(state, label: nil, note: nil)
      status = Badges.status(state)
      tag.span(class: "status-badge tone-#{status.tone}", data: { admin_status: status.tone }) do
        safe_join([admin_icon(status.icon), label || status.label, (tag.span(note, class: 'text-warning') if note)].compact)
      end
    end

    def admin_number(value)
      tag.span(number_with_delimiter(value), class: 'tabular-nums')
    end

    # 「28曲」。数字と単位の間は空けない
    def admin_count(value, unit)
      tag.span(safe_join([admin_number(value), unit]))
    end

    # 「11/28 22:40」。今年でなければ「2025/11/28 22:40」と年を付ける（取得データは年をまたいで残る）。
    # datetime 属性に正確な時刻を入れる
    def admin_time(time)
      local = time.in_time_zone(TIME_ZONE)
      format = local.year == Time.current.in_time_zone(TIME_ZONE).year ? '%-m/%-d %H:%M' : '%Y/%-m/%-d %H:%M'
      tag.time(l(local, format:), datetime: local.iso8601)
    end

    # 外のサイトへのリンク（別のタブで開く）。URL は取得や一括編集で入り、形を確かめていないので、http・https のときだけ
    # リンクにし、それ以外（javascript: など）は文字のまま出す
    def admin_external_link(url)
      return url unless url.to_s.match?(%r{\Ahttps?://}i)

      link_to url, url, class: 'link', target: '_blank', rel: 'noopener'
    end

    def admin_days_ago(days)
      days.zero? ? '今日' : "#{days}日前"
    end

    # メニューの「更新」に添える印と、その意味（読み上げとホバーで同じ文を出す）。実行中 > 失敗 > 更新が必要 の 1 つだけ
    def admin_update_mark(update_status)
      case update_status.mark
      when :running
        percentage = update_status.active_run.percentage
        label = "実行中 #{percentage}%"
        [tag.span(class: 'nav-mark tone-running', title: label, data: { admin_nav_mark: :running }) { safe_join([admin_icon('loader-circle'), "#{percentage}%"]) }, label]
      when :failed
        [tag.span(admin_icon('circle-x'), class: 'nav-mark tone-failed', title: '前回失敗', data: { admin_nav_mark: :failed }), '前回失敗']
      when :stale
        [tag.span(admin_icon('clock-alert'), class: 'nav-mark tone-partial', title: '更新が必要', data: { admin_nav_mark: :stale }), '更新が必要']
      end
    end

    def admin_page_title(title)
      content_for(:title, title)
      title
    end
  end
end
