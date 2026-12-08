# frozen_string_literal: true

module SongServiceUrl
  # YouTube・ニコニコ動画の URL から動画 ID を取り出す。動画を指していない URL（チャンネル・再生リストなど）なら nil。
  # 保存するときに URL をそろえるのと、検索用データの書き出し（lib/export_songs.rb）、管理画面の埋め込み（Admin::LinkPreview）で
  # 同じルールを使う
  module VideoId
    YOUTUBE_HOSTS = %w[youtube.com www.youtube.com m.youtube.com].freeze
    YOUTUBE_PATH_PREFIXES = %w[shorts live embed v].freeze
    YOUTUBE_ID = /\A[\w-]{11}\z/
    YOUTUBE_MUSIC_HOST = 'music.youtube.com'
    NICOVIDEO_HOSTS = %w[nicovideo.jp www.nicovideo.jp sp.nicovideo.jp].freeze
    NICOVIDEO_ID = /\A(?:sm|nm|so)\d+\z/

    module_function

    def youtube(url)
      uri = SongServiceUrl.parse(SongServiceUrl.strip_blanks(url))
      uri && youtube_in(uri)
    end

    def nicovideo(url)
      uri = SongServiceUrl.parse(SongServiceUrl.strip_blanks(url))
      uri && nicovideo_in(uri)
    end

    # youtu.be・shorts・live・embed の URL からも取る
    def youtube_in(uri)
      segments = SongServiceUrl.path_segments(uri)
      video_id = case uri.host
                 when 'youtu.be' then segments.first
                 when *YOUTUBE_HOSTS
                   if segments == ['watch']
                     SongServiceUrl.query_value(uri, 'v')
                   elsif YOUTUBE_PATH_PREFIXES.include?(segments.first)
                     segments.second
                   end
                 end
      video_id if video_id&.match?(YOUTUBE_ID)
    end

    # YouTube Music の曲も、YouTube の動画 ID を持つ
    def youtube_music_in(uri)
      return unless uri.host == YOUTUBE_MUSIC_HOST && SongServiceUrl.path_segments(uri) == ['watch']

      video_id = SongServiceUrl.query_value(uri, 'v')
      video_id if video_id&.match?(YOUTUBE_ID)
    end

    # nico.ms・スマホ版の URL からも取る
    def nicovideo_in(uri)
      segments = SongServiceUrl.path_segments(uri)
      video_id = case uri.host
                 when 'nico.ms' then segments.first
                 when *NICOVIDEO_HOSTS then segments.second if segments.first == 'watch'
                 end
      video_id if video_id&.match?(NICOVIDEO_ID)
    end
  end
end
