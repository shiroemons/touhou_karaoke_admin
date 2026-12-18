Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  # 管理画面は HTML（と、Accept ヘッダーで頼む原曲・サークルの候補の JSON）だけを返す。.json などの拡張子つきの呼び出しは
  # テンプレートを探して 500 になるので、ルートで断る（クエリでの ?format= は Admin::BaseController で断る）
  namespace :admin, format: false do
    root to: "dashboard#show"
    get :workflow, to: "workflow#index"
    get "workflow/:workflow_key", to: "workflow#show", as: :workflow_steps
    post "workflow/:workflow_key/run", to: "workflow#run", as: :run_workflow
    get "workflow/:workflow_key/progress", to: "workflow#progress", as: :workflow_progress
    get :karaoke_song_bulk_edit, to: "karaoke_song_bulk_edits#index"
    post :karaoke_song_bulk_edit, to: "karaoke_song_bulk_edits#update"
    get "karaoke_song_bulk_edit/original_song_options", to: "karaoke_song_bulk_edits#original_song_options", as: :karaoke_song_bulk_edit_original_song_options
    post "karaoke_song_bulk_edit/resolve_original_songs", to: "karaoke_song_bulk_edits#resolve_original_songs", as: :karaoke_song_bulk_edit_resolve_original_songs
    get :karaoke_song_delivery_url_bulk_edit, to: "karaoke_song_delivery_url_bulk_edits#index"
    post :karaoke_song_delivery_url_bulk_edit, to: "karaoke_song_delivery_url_bulk_edits#update"
    get :original_usage, to: "original_usages#show"
    resources :song_reconciliations, only: %i[index new create] do
      post :preview, on: :collection
    end
    resources :song_reconciliation_exclusions, only: %i[index create destroy]
    resource :song_reconciliation_batch, path: 'song_reconciliations/batch', only: :create do
      post :preview
      post :reselect
    end
    # サーバーが外のページを読むので、決まった種類と数字の ID だけを受ける
    get "joysound_preview/:kind/:id", to: "joysound_previews#show", as: :joysound_preview,
                                      constraints: { kind: /song|artist/, id: /\d{1,10}/ }

    resources :originals
    resources :original_songs
    resources :karaoke_delivery_models do
      get :operation, on: :member
      post :operation, on: :member
      get :operation_progress, on: :member
    end
    resources :circles do
      # アーティストの詳細のサークルピッカーの候補（JSON。Accept ヘッダーで頼む）
      get :options, on: :collection
      get :operation, on: :collection
      post :operation, on: :collection
      get :operation_progress, on: :collection
    end
    resources :songs do
      get :operation, on: :collection
      post :operation, on: :collection
      get :operation_progress, on: :collection
      patch :original_songs, on: :member
    end
    resources :display_artists do
      get :operation, on: :collection
      post :operation, on: :collection
      get :operation_progress, on: :collection
      patch :circles, on: :member
      post :bulk_circles, on: :collection
    end
    resources :dam_songs do
      get :operation, on: :collection
      post :operation, on: :collection
      get :operation_progress, on: :collection
    end
    resources :dam_artist_urls
    resources :joysound_songs do
      get :operation, on: :collection
      post :operation, on: :collection
      get :operation_progress, on: :collection
    end
    resources :joysound_music_posts do
      get :operation, on: :collection
      post :operation, on: :collection
      get :operation_progress, on: :collection
    end
  end

  root to: redirect('/admin')
  # For details on the DSL available within this file, see https://guides.rubyonrails.org/routing.html
end
