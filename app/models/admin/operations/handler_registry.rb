module Admin
  module Operations
    class HandlerRegistry
      SONG_TSV_HANDLERS = %i[export_songs export_missing_original_songs import_songs_with_original_songs].freeze
      SONG_INTEGRITY_HANDLERS = %i[reconcile_joysound_song_duplicates].freeze
      DISPLAY_ARTIST_HANDLERS = %i[
        link_leading_name_circles
        validate_display_artist_urls
        cleanup_invalid_display_artists
        cleanup_orphan_display_artists
      ].freeze
      CIRCLE_HANDLERS = %i[cleanup_empty_circles].freeze
      JOYSOUND_MUSIC_POST_HANDLERS = %i[
        fetch_joysound_music_post_song
        register_joysound_music_post_songs
        refresh_joysound_music_post_song
        verify_joysound_music_post_songs
        update_joysound_music_post_delivery_deadline_dates
        sync_joysound_music_post_delivery_deadlines
        cleanup_expired_joysound_music_posts
        perform_full_joysound_music_post_maintenance
        run_full_joysound_music_post_maintenance
      ].freeze
      KARAOKE_CANDIDATE_HANDLERS = %i[fetch_dam_song fetch_joysound_detail].freeze

      def initialize(params:, scope:, actor_name: nil)
        @params = params
        @scope = scope
        @actor_name = OperationLogContext.actor_name(actor_name)
      end

      def resolve(handler)
        case handler.to_sym
        when *SONG_TSV_HANDLERS
          song_tsv_operation
        when *SONG_INTEGRITY_HANDLERS
          song_integrity_operation
        when *DISPLAY_ARTIST_HANDLERS
          display_artist_operation
        when *CIRCLE_HANDLERS
          circle_operation
        when *JOYSOUND_MUSIC_POST_HANDLERS
          joysound_music_post_operation
        when *KARAOKE_CANDIDATE_HANDLERS
          karaoke_candidate_operation
        end
      end

      private

      attr_reader :params, :scope, :actor_name

      def song_tsv_operation
        @song_tsv_operation ||= SongTsvOperation.new(params:, scope:)
      end

      def song_integrity_operation
        @song_integrity_operation ||= SongIntegrityOperation.new(params:, scope:)
      end

      def display_artist_operation
        @display_artist_operation ||= DisplayArtistOperation.new(params:, actor_name:)
      end

      def circle_operation
        @circle_operation ||= CircleOperation.new(params:)
      end

      def joysound_music_post_operation
        @joysound_music_post_operation ||= JoysoundMusicPostOperation.new(params:)
      end

      def karaoke_candidate_operation
        @karaoke_candidate_operation ||= KaraokeCandidateOperation.new(params:)
      end
    end
  end
end
