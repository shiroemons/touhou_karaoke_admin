# frozen_string_literal: true

module Admin
  # 外部リンクの中身の見せ方。配信曲の詳細の埋め込みと、リンクにマウスを乗せたときのプレビューが使う。
  # URL は取得や一括編集で入り、形を確かめていないので、知っている形のときだけ、取り出した ID から src を組み直す
  # （元の URL は iframe に入れない）。知らない形は nil を返し、画面ではただのリンクになる
  #
  # - player: 公式の埋め込みプレーヤー（動画・音楽の 6 サービス）。height は iframe の高さ（動画は 16:9 なので nil）
  # - page: そのページを、スマホの幅の小さい画面で見せる（DAM・おうちカラオケ・ミュージックポスト）。見るだけで、操作はさせない。
  #   width は、スマホ用の表示がないページを描く幅（描いてから縮める）。あるページは nil
  # - card: ページが iframe を断る（JOYSOUND）ので、サーバーが読んだ文字を出す（Admin::JoysoundPreviewsController）。
  #   src は iframe に入れず、小さい別の窓で開く
  LinkPreview = Data.define(:kind, :service, :label, :id, :src, :sandbox, :height, :width)

  class LinkPreview
    PLAYER_SANDBOX = 'allow-scripts allow-same-origin allow-popups allow-popups-to-escape-sandbox'
    # DAM の曲とアーティストのページは、スクリプトで中身を組み立てる。ほかのページは HTML だけで読めるので、何も許さない
    SCRIPTED_PAGE_SANDBOX = 'allow-scripts allow-same-origin'
    STATIC_PAGE_SANDBOX = ''

    # 中身を読み込んでよい相手。管理画面の CSP（frame-src）もこれを使う
    FRAME_HOSTS = %w[
      www.youtube-nocookie.com embed.nicovideo.jp embed.music.apple.com open.spotify.com music.line.me
      www.clubdam.com musicpost.joysound.com
    ].freeze

    COUNTRY = /\A[a-z]{2}\z/
    NUMBER = /\A\d{1,20}\z/
    SPOTIFY_ID = /\A[A-Za-z\d]{22}\z/
    LINE_MUSIC_ID = /\Amt[a-f\d]{16}\z/
    DAM_REQUEST_NO = /\A\d{1,6}-\d{1,4}\z/
    MUSIC_POST_ID = /\AmusicId:(\d{1,20})\z/
    # ルートの制約（joysound_preview）も同じ形にする
    JOYSOUND_ID = /\A\d{1,10}\z/

    BUILDERS = {
      'music.youtube.com' => :youtube_music,
      'music.apple.com' => :apple_music,
      'open.spotify.com' => :spotify,
      'music.line.me' => :line_music,
      'www.clubdam.com' => :dam,
      'musicpost.joysound.com' => :music_post,
      'www.joysound.com' => :joysound,
      **[*SongServiceUrl::VideoId::YOUTUBE_HOSTS, 'youtu.be'].index_with(:youtube),
      **[*SongServiceUrl::VideoId::NICOVIDEO_HOSTS, 'nico.ms'].index_with(:nicovideo)
    }.freeze

    class << self
      def for(url)
        uri = SongServiceUrl.parse(url.to_s)
        return unless uri.is_a?(URI::HTTPS) && uri.port == URI::HTTPS::DEFAULT_PORT

        builder = BUILDERS[uri.host]
        send(builder, uri, SongServiceUrl.path_segments(uri)) if builder
      end

      private

      def youtube(uri, _segments)
        video_id = SongServiceUrl::VideoId.youtube_in(uri)
        youtube_player(:youtube, 'YouTube', video_id) if video_id
      end

      def youtube_music(uri, _segments)
        video_id = SongServiceUrl::VideoId.youtube_music_in(uri)
        youtube_player(:youtube_music, 'YouTube Music', video_id) if video_id
      end

      # 見るだけで Cookie を置かれないほうのホスト。YouTube Music は埋め込みがないので、同じ動画を YouTube で出す
      def youtube_player(service, label, video_id)
        player(service, label, video_id, "https://www.youtube-nocookie.com/embed/#{video_id}")
      end

      def nicovideo(uri, _segments)
        video_id = SongServiceUrl::VideoId.nicovideo_in(uri)
        player(:nicovideo, 'ニコニコ動画', video_id, "https://embed.nicovideo.jp/watch/#{video_id}") if video_id
      end

      # アルバムの中の曲（i）だけ。パスの中のアルバム名は使わない
      def apple_music(uri, segments)
        country, type, *, album_id = segments
        track_id = SongServiceUrl.query_value(uri, 'i')
        return unless country&.match?(COUNTRY) && type == 'album' && album_id&.match?(NUMBER) && track_id&.match?(NUMBER)

        player(:apple_music, 'Apple Music', track_id, "https://embed.music.apple.com/#{country}/album/#{album_id}?i=#{track_id}", height: 175)
      end

      # theme=0 は、アルバムの色を使わない落ち着いた配色
      def spotify(_uri, segments)
        type, track_id = segments
        return unless segments.size == 2 && type == 'track' && track_id.match?(SPOTIFY_ID)

        player(:spotify, 'Spotify', track_id, "https://open.spotify.com/embed/track/#{track_id}?theme=0", height: 152)
      end

      # クエリは公式の埋め込みコードと同じ形（ないと表示が崩れる）。width は中身の幅で、iframe より広いと右が切れるので、
      # 埋め込みとプレビューの幅（384px）にする（狭い画面では、CSS の player-fixed-width が縮める）。
      # iframe の高さは、クエリの height と別に公式のコードが決めている
      def line_music(_uri, segments)
        *path, track_id = segments
        return unless path == %w[webapp track] && track_id.match?(LINE_MUSIC_ID)

        player(:line_music, 'LINE MUSIC', track_id,
               "https://music.line.me/webapp/embed/track/#{track_id}?isPC=true&autoPlay=false&width=384&height=154", height: 214)
      end

      def dam(uri, segments)
        case segments
        when %w[karaokesearch songleaf.html]
          request_no = SongServiceUrl.query_value(uri, 'requestNo')
          return unless request_no&.match?(DAM_REQUEST_NO)

          page(:dam_song, 'DAM', request_no, "https://www.clubdam.com/karaokesearch/songleaf.html?requestNo=#{request_no}", sandbox: SCRIPTED_PAGE_SANDBOX)
        when %w[karaokesearch artistleaf.html]
          artist_code = SongServiceUrl.query_value(uri, 'artistCode')
          return unless artist_code&.match?(NUMBER)

          page(:dam_artist, 'DAM', artist_code, "https://www.clubdam.com/karaokesearch/artistleaf.html?artistCode=#{artist_code}", sandbox: SCRIPTED_PAGE_SANDBOX)
        when %w[app damtomo karaokeAtDam MusicDetail.do]
          contents_id = SongServiceUrl.query_value(uri, 'contentsId')
          return unless contents_id&.match?(NUMBER)

          page(:dam_ouchikaraoke, 'おうちカラオケ', contents_id,
               "https://www.clubdam.com/app/damtomo/karaokeAtDam/MusicDetail.do?contentsId=#{contents_id}", width: 640)
        end
      end

      def music_post(_uri, segments)
        type, music = segments
        music_id = music&.slice(MUSIC_POST_ID, 1)
        return unless segments.size == 2 && type == 'music' && music_id

        page(:music_post, 'ミュージックポスト', music_id, "https://musicpost.joysound.com/music/musicId:#{music_id}")
      end

      def joysound(_uri, segments)
        *path, type, id = segments
        return unless path == %w[web search] && type.in?(%w[song artist]) && id.match?(JOYSOUND_ID)

        new(kind: :card, service: :"joysound_#{type}", label: 'JOYSOUND', id:, src: "https://www.joysound.com/web/search/#{type}/#{id}")
      end

      def player(service, label, id, src, height: nil)
        new(kind: :player, service:, label:, id:, src:, sandbox: PLAYER_SANDBOX, height:)
      end

      def page(service, label, id, src, **)
        new(kind: :page, service:, label:, id:, src:, sandbox: STATIC_PAGE_SANDBOX, **)
      end
    end

    def initialize(sandbox: nil, height: nil, width: nil, **)
      super
    end

    def player?
      kind == :player
    end

    def video?
      player? && height.nil?
    end
  end
end
