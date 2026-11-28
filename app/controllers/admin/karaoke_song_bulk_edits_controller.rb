module Admin
  class KaraokeSongBulkEditsController < BaseController
    PER_PAGE_OPTIONS = [25, 50, 100].freeze
    STATUSES = {
      'missing' => '原曲未設定',
      'linked' => '原曲設定済み',
      'all' => 'すべて'
    }.freeze

    helper_method :karaoke_song_bulk_edit_columns, :karaoke_song_bulk_edit_column_labels, :karaoke_song_bulk_edit_column_label,
                  :karaoke_song_bulk_edit_status_options, :karaoke_song_bulk_edit_per_page_options,
                  :karaoke_song_bulk_edit_submitted_field, :karaoke_song_bulk_edit_original_song_field

    def index
      authorize Song
      load_index
    end

    def original_song_options
      authorize Song, :index?

      original_songs = KaraokeSongBulkEditor.search_original_song_options(params[:q].to_s)

      render json: original_songs.map { |original_song| original_song_option(original_song) }
    end

    def resolve_original_songs
      authorize Song, :index?

      result = KaraokeSongBulkEditor.new(actor_name: current_user.name).resolve_original_song_titles(params[:text])

      render json: result
    end

    def update
      authorize Song, preview_request? ? :index? : :update?

      if preview_request?
        @submitted_rows = bulk_tsv.present? ? {} : song_rows
        @preview_result = if bulk_tsv.present?
                            KaraokeSongBulkEditor.new(actor_name: current_user.name).preview_from_tsv(bulk_tsv)
                          else
                            KaraokeSongBulkEditor.new(actor_name: current_user.name).preview_from_form_rows(@submitted_rows)
                          end
        load_index
        flash.now[:alert] = @preview_result.errors.join("\n") if @preview_result.errors.present?
        render :index, status: @preview_result.errors.present? ? :unprocessable_content : :ok
        return
      end

      result = if bulk_tsv.present?
                 KaraokeSongBulkEditor.new(actor_name: current_user.name).update_from_tsv(bulk_tsv)
               else
                 KaraokeSongBulkEditor.new(actor_name: current_user.name).update_from_form_rows(song_rows)
               end

      if result.errors.present?
        redirect_to admin_karaoke_song_bulk_edit_path(index_params), alert: result.errors.join("\n")
      else
        DashboardCache.invalidate! if result.updated_count.positive?
        redirect_to admin_karaoke_song_bulk_edit_path(index_params), notice: "更新が完了しました。更新件数: #{result.updated_count}件、変更なし: #{result.skipped_count}件"
      end
    end

    private

    def load_index
      @status = requested_status
      @query = params[:q].to_s.strip
      @page = [params[:page].to_i, 1].max
      @per_page = requested_per_page
      @original_song_titles = OriginalSong.non_duplicated.order(:title).pluck(:title)

      scope = filtered_scope
      @total_count = scope.except(:order).count
      @total_pages = [(@total_count.to_f / @per_page).ceil, 1].max
      @songs = scope.offset((@page - 1) * @per_page).limit(@per_page).load
    end

    def filtered_scope
      scope = policy_scope(Song)
              .includes(:display_artist, original_songs: :original)
              .left_outer_joins(:display_artist)
              .order('display_artists.name asc')
              .order(title: :asc)

      scope = case requested_status
              when 'linked'
                scope.where(id: Song.with_original_songs.select(:id))
              when 'all'
                scope
              else
                scope.missing_original_songs
              end

      apply_query(scope)
    end

    def apply_query(scope)
      return scope if @query.blank?

      pattern = "%#{Song.sanitize_sql_like(@query)}%"
      songs = Song.arel_table
      artists = DisplayArtist.arel_table
      scope.where(
        songs[:title].matches(pattern)
          .or(songs[:song_number].matches(pattern))
          .or(songs[:url].matches(pattern))
          .or(artists[:name].matches(pattern))
      )
    end

    def requested_status
      STATUSES.key?(params[:status].to_s) ? params[:status].to_s : 'missing'
    end

    def index_params
      {
        status: requested_status,
        q: params[:q].presence,
        page: params[:page].presence,
        per_page: params[:per_page].present? ? requested_per_page : nil
      }.compact
    end

    def karaoke_song_bulk_edit_columns
      KaraokeSongBulkEditor::COLUMNS
    end

    def karaoke_song_bulk_edit_column_labels
      KaraokeSongTsvColumns.labels(karaoke_song_bulk_edit_columns)
    end

    def karaoke_song_bulk_edit_column_label(column)
      KaraokeSongTsvColumns.label(column)
    end

    def karaoke_song_bulk_edit_status_options
      STATUSES
    end

    def karaoke_song_bulk_edit_per_page_options
      PER_PAGE_OPTIONS
    end

    def karaoke_song_bulk_edit_submitted_field(song, column)
      row = @submitted_rows && @submitted_rows[song.id.to_s]
      row&.key?(column) ? row[column].to_s : song.public_send(column).to_s
    end

    def karaoke_song_bulk_edit_original_song_field(song)
      row = @submitted_rows && @submitted_rows[song.id.to_s]
      row&.key?('original_songs') ? row['original_songs'].to_s : song.original_songs.map(&:title).join('/')
    end

    def requested_per_page
      value = params[:per_page]
      return PER_PAGE_OPTIONS.first if value.is_a?(Array) || value.is_a?(Hash) || value.is_a?(ActionController::Parameters)

      requested = value.to_i
      PER_PAGE_OPTIONS.include?(requested) ? requested : PER_PAGE_OPTIONS.first
    end

    def song_rows
      rows = params[:songs]
      return {} unless rows.respond_to?(:to_unsafe_h)

      rows.to_unsafe_h
    end

    def bulk_tsv
      params[:bulk_tsv].to_s.strip
    end

    def preview_request?
      params[:mode] == 'preview'
    end

    def original_song_option(original_song)
      {
        title: original_song.title,
        label: "[#{original_song.original_short_title}] #{original_song.title}"
      }
    end
  end
end
