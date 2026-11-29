# frozen_string_literal: true

# 配信曲の外部リンク（YouTube・ニコニコ動画など）の URL を、保存する前に 1 つの形にそろえる。
# 動画や曲を指す部分だけを残し、再生リスト・再生位置・共有用の値（si など）は落とす。
# そろえた形は、すでに保存されている URL の形に合わせている（そろえ直しで既存の URL が変わらないように）。
#
#   YouTube       https://www.youtube.com/watch?v={11文字のID}（youtu.be・shorts・live・embed も直す）
#   ニコニコ動画  https://www.nicovideo.jp/watch/{sm|nm|so}{数字}（nico.ms・スマホ版も直す）
#   Apple Music   パスはそのまま、クエリは i（アルバムの中の曲）だけ残す
#   YouTube Music https://music.youtube.com/watch?v={ID}、アルバムの再生リスト（list=OLAK5uy_…）だけ残す
#   Spotify       https://open.spotify.com/track/{ID}（intl-ja などの言語の部分も落とす）
#   LINE MUSIC    https://music.line.me/webapp/track/{ID}
#
# 知らない形の URL は、前後の空白を取るだけでそのまま残す（推測で書き換えて壊すより、入れたとおりに残すほうが安全）。
# 動画 ID の取り出しは SongServiceUrl::VideoId
module SongServiceUrl
  YOUTUBE_MUSIC_ALBUM_LIST = /\AOLAK5uy_[\w-]+\z/
  APPLE_MUSIC_TRACK_ID = /\A\d+\z/
  SPOTIFY_LOCALE_SEGMENT = /\Aintl-[a-z]{2}(?:-[a-z]{2})?\z/i
  # 前後から取る空白。String#strip は半角の空白・タブ・改行しか取らないので、コピーで紛れ込みやすい
  # 全角スペース・ノーブレークスペース（[[:space:]] に入る）と、見えないゼロ幅の文字（入らない）も取る
  BLANK = /[[:space:]​-‍⁠﻿]/
  SURROUNDING_BLANKS = /\A#{BLANK}+|#{BLANK}+\z/

  module_function

  def normalize(column, url)
    case column.to_s
    when 'youtube_url' then youtube(url)
    when 'nicovideo_url' then nicovideo(url)
    when 'apple_music_url' then apple_music(url)
    when 'youtube_music_url' then youtube_music(url)
    when 'spotify_url' then spotify(url)
    when 'line_music_url' then line_music(url)
    else strip_blanks(url)
    end
  end

  def strip_blanks(url)
    url.to_s.gsub(SURROUNDING_BLANKS, '')
  end

  def youtube(url)
    rewrite(url) do |uri|
      video_id = VideoId.youtube_in(uri)
      "https://www.youtube.com/watch?#{URI.encode_www_form(v: video_id)}" if video_id
    end
  end

  def nicovideo(url)
    rewrite(url) do |uri|
      video_id = VideoId.nicovideo_in(uri)
      "https://www.nicovideo.jp/watch/#{video_id}" if video_id
    end
  end

  def apple_music(url)
    rewrite(url) do |uri, segments|
      next unless uri.host == 'music.apple.com' && segments.any?

      track_id = query_value(uri, 'i')
      query = track_id&.match?(APPLE_MUSIC_TRACK_ID) ? "?#{URI.encode_www_form(i: track_id)}" : ''
      "https://music.apple.com/#{segments.join('/')}#{query}"
    end
  end

  def youtube_music(url)
    rewrite(url) do |uri, segments|
      next unless uri.host == 'music.youtube.com' && segments == ['watch']

      video_id = query_value(uri, 'v')
      next unless video_id&.match?(VideoId::YOUTUBE_ID)

      album_list = query_value(uri, 'list')
      album_list = nil unless album_list&.match?(YOUTUBE_MUSIC_ALBUM_LIST)
      "https://music.youtube.com/watch?#{URI.encode_www_form({ v: video_id, list: album_list }.compact)}"
    end
  end

  def spotify(url)
    rewrite(url) do |uri, segments|
      next unless uri.host == 'open.spotify.com'

      segments = segments.drop(1) if segments.first&.match?(SPOTIFY_LOCALE_SEGMENT)
      "https://open.spotify.com/#{segments.join('/')}" if segments.any?
    end
  end

  def line_music(url)
    rewrite(url) do |uri, segments|
      "https://music.line.me/#{segments.join('/')}" if uri.host == 'music.line.me' && segments.first == 'webapp'
    end
  end

  # URL を読めたらブロックに渡し、ブロックが返した形にする。読めない・ブロックが nil を返したら、空白を取っただけの値を返す
  def rewrite(url)
    value = strip_blanks(url)
    uri = parse(value)
    return value unless uri

    (yield uri, path_segments(uri)).presence || value
  end

  # 「www.youtube.com/watch?v=…」のように https:// を付け忘れた URL も読む。
  # ブラウザからコピーした日本語入りの URL（Apple Music のアルバム名など）は、保存済みの URL と同じく %E3… の形にする
  def parse(value)
    return if value.empty?

    value = "https://#{value}" unless value.match?(%r{\A[a-z][a-z\d+.-]*://}i)
    value = value.gsub(/[^\x00-\x7F]+/) { |text| ERB::Util.url_encode(text) }
    uri = URI.parse(value)
    return unless uri.is_a?(URI::HTTP) && uri.host.present?

    uri.host = uri.host.downcase
    uri
  rescue URI::InvalidURIError
    nil
  end

  def path_segments(uri)
    uri.path.to_s.split('/').reject(&:empty?)
  end

  def query_value(uri, key)
    return if uri.query.blank?

    URI.decode_www_form(uri.query).assoc(key)&.last
  rescue ArgumentError
    nil
  end
end
