module Admin
  class KaraokeSongBulkEditsController < BaseController
    # 呼び名は配信曲の一覧のチップ（原曲未紐付け）とそろえる
    STATUSES = {
      'missing' => '未紐付け',
      'linked' => '紐付け済み',
      'all' => 'すべて'
    }.freeze

    helper_method :karaoke_song_bulk_edit_columns, :karaoke_song_bulk_edit_column_labels, :karaoke_song_bulk_edit_column_label,
                  :karaoke_song_bulk_edit_status_options,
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
        # TSV は描き直した欄に残す（チェックのあとの「反映」で同じ TSV を送る。エラーのときは直して送り直せる）
        @bulk_tsv = bulk_tsv.presence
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
        redirect_to admin_karaoke_song_bulk_edit_path(index_params), notice: "更新が完了しました。更新件数: #{result.updated_count}件、変更なし: #{result.skipped_count}件"
      end
    end

    private

    def load_index
      @status = requested_status
      @query = params[:q].to_s.strip
      @original_song_titles = OriginalSong.non_duplicated.order(:title).pluck(:title)

      # 検索と絞り込みは配信曲の一覧と同じ ResourceIndexQuery に任せる（検索の対象も一覧と同じになる）。
      # 借りるのは絞り込みだけ（records は一覧の表示用の列も読むので使わない）。並びは base_scope、ページ送りは一覧と同じ丸め
      query = Admin::ResourceIndexQuery.new(resource: song_resource, params: query_params, scope: base_scope, list: song_resource.list)
      window = Admin::PageWindow.new(requested: params[:page], total_count: query.filtered_count, per_page: song_resource.list.per_page)
      @page = window.page
      @total_count = window.total_count
      @total_pages = window.total_pages
      @songs = window.paginate(query.filtered_scope).load
    end

    def song_resource
      Admin::ResourceRegistry.fetch(:song)
    end

    # 並びは今までどおりアーティスト名 → タイトル（同じ並びの曲が多いので、最後に id でページ送りを安定させる）
    def base_scope
      policy_scope(Song)
        .includes(original_songs: :original)
        .left_outer_joins(:display_artist)
        .order('display_artists.name asc')
        .order(title: :asc, id: :asc)
    end

    # 表示対象（status）は URL の値のまま受け、一覧の「原曲紐付け」の絞り込みに言い換える
    def query_params
      filters = { 'missing' => { original_link: 'missing' }, 'linked' => { original_link: 'linked' } }.fetch(requested_status, {})
      ActionController::Parameters.new(q: @query.presence, filters:)
    end

    def requested_status
      STATUSES.key?(params[:status].to_s) ? params[:status].to_s : 'missing'
    end

    def index_params
      {
        status: requested_status,
        q: params[:q].presence,
        page: params[:page].presence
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

    def karaoke_song_bulk_edit_submitted_field(song, column)
      row = @submitted_rows && @submitted_rows[song.id.to_s]
      row&.key?(column) ? row[column].to_s : song.public_send(column).to_s
    end

    def karaoke_song_bulk_edit_original_song_field(song)
      row = @submitted_rows && @submitted_rows[song.id.to_s]
      row&.key?('original_songs') ? row['original_songs'].to_s : song.original_songs.map(&:title).join('/')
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
