# frozen_string_literal: true

module Admin
  # 管理画面の左メニュー。並び・アイコン・現在地の決め方はここだけで持つ。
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
                           controllers: %w[karaoke_song_bulk_edits song_reconciliations song_reconciliation_batches])
                ]),
      Group.new(label: 'データ', collapsible: false, items: [
                  Item.new(key: :songs, label: '配信曲', icon: 'mic-vocal', path_helper: :admin_songs_path,
                           controllers: %w[songs karaoke_song_delivery_url_bulk_edits]),
                  Item.new(key: :display_artists, label: 'アーティスト', icon: 'users', path_helper: :admin_display_artists_path, controllers: %w[display_artists]),
                  Item.new(key: :circles, label: 'サークル', icon: 'disc-3', path_helper: :admin_circles_path, controllers: %w[circles]),
                  Item.new(key: :original_songs, label: '原曲', icon: 'music', path_helper: :admin_original_songs_path,
                           controllers: %w[original_songs originals original_usages])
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

    # 左メニューの 1 項目に入る、同じ仲間の画面への切り替え（一覧の上のタブ）。一覧でない画面も並べられるよう、リソースではなくここで持つ
    Tab = Data.define(:label, :path_helper, :controller)

    TABS = [
      [
        Tab.new(label: '原曲', path_helper: :admin_original_songs_path, controller: 'original_songs'),
        Tab.new(label: '原作', path_helper: :admin_originals_path, controller: 'originals'),
        Tab.new(label: '使用曲数', path_helper: :admin_original_usage_path, controller: 'original_usages')
      ],
      [
        Tab.new(label: 'DAM候補', path_helper: :admin_dam_songs_path, controller: 'dam_songs'),
        Tab.new(label: 'DAMアーティストURL', path_helper: :admin_dam_artist_urls_path, controller: 'dam_artist_urls')
      ]
    ].freeze

    module_function

    def items
      GROUPS.flat_map(&:items)
    end

    def current_item(controller_name)
      items.find { |item| item.controllers.include?(controller_name.to_s) }
    end

    # その画面が入っているタブの組（なければ空）
    def tabs(controller_name)
      TABS.find { |tabs| tabs.any? { |tab| tab.controller == controller_name.to_s } } || []
    end
  end
end
