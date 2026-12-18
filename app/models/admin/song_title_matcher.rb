# frozen_string_literal: true

module Admin
  class SongTitleMatcher
    Match = Data.define(:confidence, :reason)
    LEVELS = { 'high' => '信頼度 高', 'review' => '要確認', 'reference' => '参考候補' }.freeze
    JOYSOUND_SUFFIX = /《(本人映像|本人歌唱映像|レコおと(?:\(うたいり\))?|ボーカルアシスト)》\z/

    attr_reader :key

    def initialize(song)
      @song = song
      @normalized = normalize(song.title)
      @suffix = normalized[JOYSOUND_SUFFIX, 1] if song.karaoke_type == 'JOYSOUND'
      @base = suffix ? normalized.delete_suffix("《#{suffix}》") : normalized
      @plain = base.delete('・')
      @stem = split_title
      # グループ化に使う粗いキーだけで採用せず、参加者や副題は両側を見て判定する。
      @key = stem.sub(/[!?]+\z/, '')
    end

    def match(other, same_originals:)
      return unless key == other.key && key.match?(/[[:alnum:]]/)
      return Match.new('high', '曲名一致') if song.title == other.song.title
      return Match.new('high', '全半角・大小文字・空白・波線の違い') if normalized == other.normalized

      reasons = [suffix, other.suffix].compact
      video_only = reasons == ['本人映像']
      if plain == other.plain
        return Match.new('high', '原曲一致・本人映像の表記のみ') if same_originals && base == other.base && video_only

        reasons << '中黒の違い' if base != other.base
        return Match.new('review', reasons.join('・'))
      end

      detail = reference_reason(other)
      return unless detail

      if same_originals && (reasons.empty? || video_only)
        mark = differing_punctuation_count(other)
        return Match.new('high', ['原曲一致', *reasons, "末尾の「#{mark}」の数"].join('・')) if mark
      end

      Match.new('reference', (reasons << detail).join('・'))
    end

    protected

    attr_reader :song, :normalized, :suffix, :base, :plain, :stem, :guest, :subtitle

    def credits?(name)
      normalize(song.display_artist.name).delete('・').tr('、', ',').end_with?("feat.#{name}")
    end

    private

    def normalize(text)
      text.unicode_normalize(:nfkc).downcase.tr('〜∼', '~').gsub(/[[:space:]]+/, '')
    end

    def split_title
      # 「feat. 歌手 (Remix)」や複数の版名をまとめて消すと別アレンジまで一致してしまう。
      if (credit = plain.match(/\A(.+?)(?:\(feat\.([^()]+)\)|feat\.([^()]+))\z/))
        @guest = (credit[2] || credit[3]).tr('、', ',')
        credit[1]
      elsif (caption = plain.match(/\A([^~]+)~([ぁ-ゖァ-ヺー一-龯々!?]+)~\z/))
        @subtitle = caption[2]
        caption[1]
      else
        plain
      end
    end

    # 記号の種類の変更や中黒の違いまで同時に許容しないよう、加工前の曲名本体で比べる。
    def differing_punctuation_count(other)
      return '!' if base.sub(/!+\z/, '') == other.base.sub(/!+\z/, '')

      '?' if base.sub(/\?+\z/, '') == other.base.sub(/\?+\z/, '')
    end

    def reference_reason(other)
      if guest && other.guest
        return 'feat.の括弧・区切りの違い' if guest == other.guest && stem == other.stem

        return
      end
      return if key.scan(/[[:alnum:]]/).size < 4

      if guest || other.guest
        return if subtitle || other.subtitle || stem != other.stem

        confirmed = guest ? other.credits?(guest) : credits?(other.guest)
        'feat.の参加者が相手のアーティスト欄に一致' if confirmed
      elsif subtitle || other.subtitle
        return if (subtitle || other.subtitle).match?(/リミックス|アレンジ|バージョン|ライブ|カバー|別版|生音|オリカラ/)

        '片方にだけ副題あり' if stem == other.stem && !(subtitle && other.subtitle)
      else
        '末尾の「!」「?」の違い'
      end
    end
  end
end
