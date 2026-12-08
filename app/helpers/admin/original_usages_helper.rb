# frozen_string_literal: true

module Admin
  module OriginalUsagesHelper
    SWITCH_LABELS = {
      by: { heading: 'まとめ方', works: '原作ごと', songs: '原曲ごと' },
      order: { heading: '並べ替え', ranked: '多い順', original: '原曲順' }
    }.freeze

    # 片方を切り替えても、もう片方の選び方は変えない。初めの表示の値は URL に入れない
    def usage_switch(name, selected)
      choices = OriginalUsagesController::CHOICES
      labels = SWITCH_LABELS.fetch(name)
      links = choices.fetch(name).map do |value|
        query = selected.merge(name => value).reject { |key, chosen| chosen == choices.fetch(key).first }
        current = selected[name] == value
        link_to labels.fetch(value), admin_original_usage_path(query), class: ['btn btn-sm join-item', (current ? 'btn-neutral' : 'btn-plain')],
                                                                       aria: { current: ('true' if current) }
      end

      tag.nav(safe_join(links), class: 'join', aria: { label: labels.fetch(:heading) }, data: { admin_usage_switch: name })
    end

    # 上位だけを原曲順に並べても、抜けた曲があって順に見られない。原曲順では全部の原曲を出す
    def usage_chart(selected)
      return 'works' if selected[:by] == :works

      selected[:order] == :original ? 'all_songs' : 'top_songs'
    end

    # その原作・原曲を使っている配信曲の一覧へのリンク。件数は行き先の一覧と必ず一致する（テストで確かめるので、数を属性にも持たせる）
    def usage_link(item, **, &)
      filter = item.is_a?(OriginalUsage::Work) ? :original_code : :original_song_code
      link_to(admin_songs_path(filters: { filter => item.record.code }), data: { admin_count: item.count }, **, &)
    end

    # 棒には見える最小の幅がある。0 曲では描かず、1 曲でもある行と見分けられるようにする
    def usage_bar(count, largest)
      tag.span(class: 'usage-bar', aria: { hidden: true }) do
        tag.span(style: "inline-size: #{(count * 100.0 / largest).round(2)}%") if count.positive?
      end
    end

    # 1 マスが原曲 1 曲。読み上げでは、開いた中の原曲の一覧が同じことを伝える
    def usage_cells(songs)
      cells = songs.map { |song| tag.span(class: 'usage-cell', data: { level: song.level }, title: "#{song.record.title} #{number_with_delimiter(song.count)}曲") }
      tag.span(safe_join(cells), class: 'usage-cells', aria: { hidden: true })
    end

    # 濃さの凡例の名前。0 曲・1〜4・…・50 以上
    def usage_level_labels
      ranges = OriginalUsage::LEVELS.each_cons(2).map { |from, upto| "#{from}〜#{upto - 1}" }
      ['0曲', *ranges, "#{OriginalUsage::LEVELS.last}以上"]
    end
  end
end
