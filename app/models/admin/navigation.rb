# frozen_string_literal: true

module Admin
  # 新しい外枠（admin_next）の左メニュー。並び・アイコン・現在地の決め方はここだけで持つ。
  # 詳細・編集や、タブとして親の画面に入った一覧（原作 → 原曲、DAMアーティストURL → DAM候補など）は、親の項目を現在地にする
  module Navigation
    Item = Data.define(:key, :label, :icon, :path_helper, :controllers)
    Group = Data.define(:label, :items, :collapsible)

    GROUPS = [
      Group.new(label: nil, collapsible: false, items: [
                  Item.new(key: :home, label: 'ホーム', icon: 'house', path_helper: :admin_root_path, controllers: %w[dashboard])
                ]),
      Group.new(label: '作業', collapsible: false, items: [
                  Item.new(key: :workflow, label: '更新', icon: 'refresh-cw', path_helper: :admin_workflow_path, controllers: %w[workflow]),
                  Item.new(key: :original_link, label: '原曲紐付け', icon: 'link', path_helper: :admin_karaoke_song_bulk_edit_path,
                           controllers: %w[karaoke_song_bulk_edits])
                ]),
      Group.new(label: 'データ', collapsible: false, items: [
                  Item.new(key: :songs, label: '配信曲', icon: 'mic-vocal', path_helper: :admin_songs_path,
                           controllers: %w[songs song_with_dam_ouchikaraokes song_with_joysound_utasukis karaoke_song_delivery_url_bulk_edits]),
                  Item.new(key: :display_artists, label: 'アーティスト', icon: 'users', path_helper: :admin_display_artists_path, controllers: %w[display_artists]),
                  Item.new(key: :circles, label: 'サークル', icon: 'disc-3', path_helper: :admin_circles_path, controllers: %w[circles]),
                  Item.new(key: :original_songs, label: '原曲', icon: 'music', path_helper: :admin_original_songs_path, controllers: %w[original_songs originals])
                ]),
      Group.new(label: '取得データ', collapsible: true, items: [
                  Item.new(key: :joysound_music_posts, label: 'ミュージックポスト', icon: 'mail', path_helper: :admin_joysound_music_posts_path,
                           controllers: %w[joysound_music_posts]),
                  Item.new(key: :joysound_songs, label: 'JOYSOUND候補', icon: 'audio-lines', path_helper: :admin_joysound_songs_path, controllers: %w[joysound_songs]),
                  Item.new(key: :dam_songs, label: 'DAM候補', icon: 'music-2', path_helper: :admin_dam_songs_path, controllers: %w[dam_songs dam_artist_urls])
                ]),
      Group.new(label: nil, collapsible: false, items: [
                  Item.new(key: :karaoke_delivery_models, label: '配信機種', icon: 'radio', path_helper: :admin_karaoke_delivery_models_path,
                           controllers: %w[karaoke_delivery_models])
                ])
    ].freeze

    # 新しい外枠に切り替え済みの画面。ここにない画面へは Turbo を使わず普通に移動する
    # （旧画面は Turbo を読み込まないため。段階的な切り替えが終わったら消す）
    NEXT_SCREENS = %i[home workflow songs].freeze

    module_function

    def current_item(controller_name)
      GROUPS.flat_map(&:items).find { |item| item.controllers.include?(controller_name.to_s) }
    end

    def next_screen?(item_key)
      NEXT_SCREENS.include?(item_key)
    end
  end
end
