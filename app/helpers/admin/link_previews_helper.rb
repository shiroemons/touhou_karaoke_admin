# frozen_string_literal: true

module Admin
  # 外部リンクの中身の見せ方（Admin::LinkPreview）を HTML にする。iframe の属性はここだけで決める
  module LinkPreviewsHelper
    # 外のサイトへのリンク（別のタブで開く）。URL は取得や一括編集で入り、形を確かめていないので、http・https のときだけ
    # リンクにし、それ以外（javascript: など）は文字のまま出す。
    # 中身を見せられるリンクには、プレビューの中身を <template> で添える（マウスを乗せると link-preview が複製して出す。
    # template の中は、複製するまで読み込まれない）。リンクの名前が URL のままになるよう、<a> の外に置く
    def admin_external_link(url)
      return url unless url.to_s.match?(%r{\Ahttps?://}i)

      link = link_to(url, url, class: 'link', target: '_blank', rel: 'noopener')
      preview = LinkPreview.for(url)
      return link unless preview

      # 遷移先の画面ではないものは、そう分かる見出しにする
      heading = preview.player? ? "#{preview.label}（公式プレーヤー）" : preview.label
      tag.span(safe_join([link, content_tag(:template, admin_link_preview(preview))]), data: { link_preview: heading })
    end

    def admin_link_preview(preview)
      title = "#{preview.label}のプレビュー"
      case preview.kind
      when :player then admin_preview_iframe(preview, title:, src: preview.src)
      when :page
        iframe = admin_preview_iframe(preview, title:, src: preview.src, data: { action: 'load->link-preview#loaded' })
        # 見るだけなので、箱ごと操作できなくする（中のリンクで別のページへ移れてしまう）
        tag.div(iframe, class: 'preview-page', inert: true)
      when :card then safe_join([admin_joysound_frame(preview), admin_small_window_button(preview)])
      end
    end

    # 配信曲の詳細に埋め込むプレーヤー（[名前, LinkPreview] の並び）。動画を先に、音楽をあとに並べ、高さの違うものを隣に置かない。
    # YouTube と YouTube Music が同じ動画のことがあるので、同じものは 1 つにまとめる
    def admin_song_players(song)
      ::Song::SERVICE_URL_COLUMNS.filter_map { |column| LinkPreview.for(song.public_send(column)) }
                                 .select(&:player?)
                                 .group_by(&:src)
                                 .map { |_src, same| [same.map(&:label).join(' / '), same.first] }
                                 .partition { |_name, player| player.video? }
                                 .flatten(1)
    end

    # 画面に見えるまで読み込まない（players が data-player-src を src に入れる）。
    # id は中身ごとに変える。保存のあとの読み直し（morph）で、URL の変わらないプレーヤーは残り、変えたものは作り直される
    def admin_embedded_player(preview, title:)
      admin_preview_iframe(preview, title:, id: "admin-player-#{preview.service.to_s.dasherize}-#{preview.id}",
                                    data: { player_src: preview.src, players_target: 'player' })
    end

    # referrerpolicy は、オリジンだけを送る（送らないと、YouTube が再生を断る）
    def admin_preview_iframe(preview, **)
      player = preview.player?
      style = if preview.height then "--player-height: #{preview.height}px"
              elsif preview.width then "--page-width: #{preview.width}"
              end
      tag.iframe(class: class_names(player:, 'player-fixed-width': preview.service == :line_music).presence, style:, sandbox: preview.sandbox,
                 allow: ('encrypted-media; fullscreen' if player), referrerpolicy: 'strict-origin-when-cross-origin', **)
    end

    def admin_joysound_frame(preview)
      kind = preview.service.to_s.delete_prefix('joysound_')
      turbo_frame_tag(admin_joysound_frame_id(kind, preview.id), src: admin_joysound_preview_path(kind:, id: preview.id))
    end

    def admin_joysound_frame_id(kind, id)
      "admin-joysound-preview-#{kind}-#{id}"
    end

    # 読み込み中や読めなかったときも押せるよう、枠（turbo-frame）の外に置く
    def admin_small_window_button(preview)
      label = safe_join([admin_icon('external-link'), '小さい窓で開く'])
      data = { action: 'link-preview#openWindow', link_preview_url_param: preview.src }
      tag.div(tag.button(label, type: 'button', class: 'btn btn-xs btn-plain', data:), class: 'px-2 pb-1')
    end

    # 外部リンクと、その URL をコピーするボタン。name は「YouTube」など
    def admin_copyable_link(url, name)
      button = tag.button(admin_icon('copy'), type: 'button', class: 'btn btn-ghost btn-xs btn-square max-md:min-w-11',
                                              title: 'URL をコピー', aria: { label: "#{name} の URL をコピー" },
                                              data: { controller: 'clipboard', action: 'clipboard#copy', clipboard_text_value: url })
      tag.div(safe_join([tag.span(admin_external_link(url), class: 'min-w-0 break-all'), button]), class: 'flex items-center gap-1')
    end
  end
end
