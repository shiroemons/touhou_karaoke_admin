# frozen_string_literal: true

module Admin
  module Resources
    # DAMアーティストURLの一覧の定義（DAM候補とタブの組）。リソースの定義が長くなりすぎないよう分けておく
    module DamArtistUrlList
      private

      def dam_artist_url_list
        list(
          search_placeholder: 'URL・artistCode',
          tabs: %i[dam_song dam_artist_url],
          columns: [
            column(:url, label: 'アーティスト（URL）', priority: :primary, sort: :url, cell: :dam_artist_url_url, width: :main),
            column(:registration, label: '登録', priority: :primary, cell: :dam_artist_url_registration),
            column(:created_at, label: '追加日', sort: :created_at, format: :date, width: :date)
          ],
          chips: [chip(:registration, :unregistered, label: '未登録')],
          # 登録済みのアーティスト（ID と名前）は、dam_artist_url_registration_filter と同じ条件（DAM のアーティストと URL が一致）の
          # 最初の 1 件を相関サブクエリで 1 回の SELECT に入れる
          select: %w[id name].to_h { |column| ["list_artist_#{column}", registered_dam_artist_sql(column)] }
        )
      end

      def registered_dam_artist_sql(column)
        <<~SQL.squish
          SELECT display_artists.#{column} FROM display_artists
          WHERE display_artists.karaoke_type = 'DAM' AND display_artists.url = dam_artist_urls.url
          ORDER BY display_artists.created_at, display_artists.id LIMIT 1
        SQL
      end
    end
  end
end
