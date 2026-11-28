# frozen_string_literal: true

module Admin
  class KaraokeSongDeliveryUrlBulkEditQuery
    PER_PAGE = 50
    SORT_OPTIONS = {
      'created_at' => 'songs.created_at',
      'display_artist_name' => 'display_artists.name',
      'title' => 'songs.title',
      'karaoke_type' => 'songs.karaoke_type',
      'youtube_url' => 'songs.youtube_url',
      'nicovideo_url' => 'songs.nicovideo_url',
      'apple_music_url' => 'songs.apple_music_url',
      'youtube_music_url' => 'songs.youtube_music_url',
      'spotify_url' => 'songs.spotify_url',
      'line_music_url' => 'songs.line_music_url'
    }.freeze
    SORT_DIRECTION_OPTIONS = %w[asc desc].freeze

    def initialize(scope:, params:, karaoke_type_options:)
      @scope = scope
      @params = params
      @karaoke_type_options = karaoke_type_options
    end

    def query
      scalar_param(:q).to_s.strip
    end

    def missing_url_columns
      Array.wrap(params[:missing_url_columns]).select do |column|
        KaraokeSongDeliveryUrlBulkEditor::URL_COLUMNS.include?(column)
      end
    end

    def karaoke_type
      requested = scalar_param(:karaoke_type).to_s
      karaoke_type_options.include?(requested) ? requested : nil
    end

    def sort
      SORT_OPTIONS.key?(scalar_param(:sort).to_s) ? scalar_param(:sort).to_s : 'created_at'
    end

    def direction
      SORT_DIRECTION_OPTIONS.include?(scalar_param(:direction).to_s) ? scalar_param(:direction).to_s : 'desc'
    end

    # 総ページ数で丸める（反映で行が減ると最後のページが消えて空のページに戻るのと、大きすぎる番号で OFFSET があふれるのを防ぐ）
    def page
      requested_page = scalar_param(:page).to_i
      requested_page = 1 unless requested_page.positive?
      [requested_page, total_pages].min
    end

    # 件数の切り替えはなくし、配信曲の一覧と同じ 50 件に固定する
    def per_page
      PER_PAGE
    end

    def total_count
      @total_count ||= filtered_scope.except(:order, :includes).count
    end

    def total_pages
      [(total_count.to_f / per_page).ceil, 1].max
    end

    def songs
      filtered_scope.offset((page - 1) * per_page).limit(per_page)
    end

    def index_params
      {
        q: query.presence,
        missing_url_columns: missing_url_columns.presence,
        karaoke_type: karaoke_type.presence,
        sort: scalar_param(:sort).present? ? sort : nil,
        direction: scalar_param(:direction).present? ? direction : nil,
        page: scalar_param(:page).presence
      }.compact
    end

    private

    attr_reader :scope, :params, :karaoke_type_options

    def filtered_scope
      @filtered_scope ||= begin
        scoped = searched_scope.includes(:display_artist, original_songs: :original).left_outer_joins(:display_artist)
        scoped = apply_missing_url_filters(scoped)
        scoped = apply_karaoke_type_filter(scoped)
        apply_order(scoped)
      end
    end

    # 検索は配信曲の一覧と同じ ResourceIndexQuery に任せる（対象も一覧と同じで、URL では当たらない）
    def searched_scope
      song_resource = Admin::ResourceRegistry.fetch(:song)
      Admin::ResourceIndexQuery.new(resource: song_resource, params: { q: query.presence }, scope:, list: song_resource.list).filtered_scope
    end

    def apply_missing_url_filters(scoped)
      missing_url_columns.reduce(scoped) do |filtered_scope, column|
        songs = Song.arel_table
        filtered_scope.where(songs[column].eq('').or(songs[column].eq(nil)))
      end
    end

    def apply_karaoke_type_filter(scoped)
      return scoped if karaoke_type.blank?

      scoped.where(karaoke_type:)
    end

    def apply_order(scoped)
      sort_expression = SORT_OPTIONS.fetch(sort)
      scoped.reorder(Arel.sql("#{sort_expression} #{direction.upcase}"), title: :asc)
    end

    def scalar_param(key)
      value = params[key]
      return nil if value.is_a?(Array) || value.is_a?(Hash) || value.is_a?(ActionController::Parameters)

      value
    end
  end
end
