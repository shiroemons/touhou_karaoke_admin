# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_18_000000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pgcrypto"

  create_table "admin_change_logs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "resource_key", null: false
    t.string "resource_label", null: false
    t.string "record_type", null: false
    t.string "record_id", null: false
    t.string "record_title", null: false
    t.string "event", null: false
    t.jsonb "changed_fields", default: {}, null: false
    t.string "actor_name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["resource_key", "event", "created_at"], name: "idx_on_resource_key_event_created_at_52ad5a2e22"
    t.index ["resource_key", "record_id", "created_at"], name: "idx_on_resource_key_record_id_created_at_9dbc540c37"
  end

  create_table "admin_operation_progresses", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "state", null: false
    t.integer "percentage", default: 0, null: false
    t.string "status", null: false
    t.string "label", null: false
    t.text "detail"
    t.integer "current"
    t.integer "total"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "operation_key"
    t.datetime "finished_at"
    t.jsonb "result", default: {}, null: false
    t.index ["operation_key", "created_at"], name: "index_admin_operation_progresses_on_key_and_created_at"
    t.index ["updated_at"], name: "index_admin_operation_progresses_on_updated_at"
  end

  create_table "admin_song_reconciliation_exclusions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "dam_id", null: false
    t.uuid "joy_id", null: false
    t.string "actor_name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["dam_id", "joy_id"], name: "idx_on_dam_id_joy_id_a4d8c11606", unique: true
    t.index ["joy_id"], name: "index_admin_song_reconciliation_exclusions_on_joy_id"
  end

  create_table "circles", id: :uuid, default: -> { "public.gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_circles_on_name", unique: true
  end

  create_table "dam_artist_urls", id: :uuid, default: -> { "public.gen_random_uuid()" }, force: :cascade do |t|
    t.string "url", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["url"], name: "index_dam_artist_urls_on_url", unique: true
  end

  create_table "dam_songs", id: :uuid, default: -> { "public.gen_random_uuid()" }, force: :cascade do |t|
    t.string "title", null: false
    t.string "url", null: false
    t.uuid "display_artist_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_dam_songs_on_created_at"
    t.index ["display_artist_id"], name: "index_dam_songs_on_display_artist_id"
    t.index ["url"], name: "index_dam_songs_on_url"
  end

  create_table "display_artists", id: :uuid, default: -> { "public.gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "name_reading", default: "", null: false
    t.string "karaoke_type", null: false
    t.string "url", default: "", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_display_artists_on_created_at"
    t.index ["karaoke_type", "name"], name: "index_display_artists_on_karaoke_type_and_name"
    t.index ["karaoke_type", "url", "name_reading"], name: "index_display_artists_on_karaoke_type_and_url_and_name_reading"
  end

  create_table "display_artists_circles", id: :uuid, default: -> { "public.gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "display_artist_id", null: false
    t.uuid "circle_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["circle_id"], name: "index_display_artists_circles_on_circle_id"
    t.index ["display_artist_id", "circle_id"], name: "idx_display_artists_circles_unique_artist_circle", unique: true
    t.index ["display_artist_id"], name: "index_display_artists_circles_on_display_artist_id"
  end

  create_table "joysound_music_posts", id: :uuid, default: -> { "public.gen_random_uuid()" }, force: :cascade do |t|
    t.string "title", null: false
    t.string "artist", null: false
    t.string "producer", null: false
    t.date "delivery_deadline_on", null: false
    t.string "url", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "joysound_url", default: "", null: false
    t.index ["created_at"], name: "index_joysound_music_posts_on_created_at"
    t.index ["delivery_deadline_on"], name: "index_joysound_music_posts_on_delivery_deadline_on"
    t.index ["joysound_url"], name: "index_joysound_music_posts_on_joysound_url"
    t.index ["url"], name: "index_joysound_music_posts_on_url"
  end

  create_table "joysound_songs", id: :uuid, default: -> { "public.gen_random_uuid()" }, force: :cascade do |t|
    t.string "display_title", null: false
    t.string "url", null: false
    t.boolean "smartphone_service_enabled", default: false, null: false
    t.boolean "home_karaoke_enabled", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_joysound_songs_on_created_at"
    t.index ["url"], name: "index_joysound_songs_on_url"
  end

  create_table "karaoke_delivery_models", id: :uuid, default: -> { "public.gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "karaoke_type", null: false
    t.integer "order", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name", "karaoke_type"], name: "index_karaoke_delivery_models_on_name_and_karaoke_type", unique: true
    t.index ["order"], name: "index_karaoke_delivery_models_on_order"
  end

  create_table "original_songs", primary_key: "code", id: :string, force: :cascade do |t|
    t.string "original_code", null: false
    t.string "title", null: false
    t.string "composer", default: "", null: false
    t.integer "track_number", null: false
    t.boolean "is_duplicate", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_original_songs_on_code", unique: true
    t.index ["original_code"], name: "index_original_songs_on_original_code"
  end

  create_table "originals", primary_key: "code", id: :string, force: :cascade do |t|
    t.string "title", null: false
    t.string "short_title", null: false
    t.string "original_type", null: false
    t.float "series_order", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "solid_cache_entries", force: :cascade do |t|
    t.binary "key", null: false
    t.binary "value", null: false
    t.datetime "created_at", null: false
    t.bigint "key_hash", null: false
    t.integer "byte_size", null: false
    t.index ["byte_size"], name: "index_solid_cache_entries_on_byte_size"
    t.index ["key_hash", "byte_size"], name: "index_solid_cache_entries_on_key_hash_and_byte_size"
    t.index ["key_hash"], name: "index_solid_cache_entries_on_key_hash", unique: true
  end

  create_table "song_original_songs", id: :uuid, default: -> { "public.gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "song_id", null: false
    t.string "original_song_code", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["original_song_code"], name: "index_song_original_songs_on_original_song_code"
    t.index ["song_id"], name: "index_song_original_songs_on_song_id"
  end

  create_table "song_with_dam_ouchikaraokes", id: :uuid, default: -> { "public.gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "song_id", null: false
    t.string "url", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["song_id"], name: "index_song_with_dam_ouchikaraokes_on_song_id"
  end

  create_table "song_with_joysound_utasukis", id: :uuid, default: -> { "public.gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "song_id", null: false
    t.date "delivery_deadline_date", null: false
    t.string "url", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["song_id"], name: "index_song_with_joysound_utasukis_on_song_id", unique: true
    t.index ["url"], name: "index_song_with_joysound_utasukis_on_url", unique: true
  end

  create_table "songs", id: :uuid, default: -> { "public.gen_random_uuid()" }, force: :cascade do |t|
    t.string "title", null: false
    t.string "title_reading", default: "", null: false
    t.uuid "display_artist_id", null: false
    t.string "karaoke_type", null: false
    t.string "song_number", default: "", null: false
    t.string "url", default: "", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "youtube_url", default: "", null: false
    t.string "nicovideo_url", default: "", null: false
    t.string "apple_music_url", default: "", null: false
    t.string "youtube_music_url", default: "", null: false
    t.string "spotify_url", default: "", null: false
    t.string "line_music_url", default: "", null: false
    t.index ["created_at"], name: "index_songs_on_created_at"
    t.index ["display_artist_id"], name: "index_songs_on_display_artist_id"
    t.index ["karaoke_type", "created_at"], name: "index_songs_on_karaoke_type_and_created_at"
    t.index ["karaoke_type", "url", "title"], name: "index_songs_on_karaoke_type_and_url_and_title", unique: true, where: "((url)::text <> ''::text)"
  end

  create_table "songs_karaoke_delivery_models", id: :uuid, default: -> { "public.gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "song_id", null: false
    t.uuid "karaoke_delivery_model_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["karaoke_delivery_model_id"], name: "idx_songs_karaoke_delivery_models_on_karaoke_delivery_model_id"
    t.index ["song_id", "karaoke_delivery_model_id"], name: "index_songs_delivery_models_on_song_and_delivery_model", unique: true
    t.index ["song_id"], name: "index_songs_karaoke_delivery_models_on_song_id"
  end

  create_table "songs_original_songs", id: :uuid, default: -> { "public.gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "song_id", null: false
    t.string "original_song_code", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["original_song_code"], name: "index_songs_original_songs_on_original_song_code"
    t.index ["song_id", "original_song_code"], name: "idx_songs_original_songs_unique_song_original", unique: true
    t.index ["song_id"], name: "index_songs_original_songs_on_song_id"
  end

  add_foreign_key "admin_song_reconciliation_exclusions", "songs", column: "dam_id", on_delete: :cascade
  add_foreign_key "admin_song_reconciliation_exclusions", "songs", column: "joy_id", on_delete: :cascade
  add_foreign_key "dam_songs", "display_artists"
  add_foreign_key "display_artists_circles", "circles"
  add_foreign_key "display_artists_circles", "display_artists"
  add_foreign_key "song_original_songs", "songs"
  add_foreign_key "song_with_dam_ouchikaraokes", "songs"
  add_foreign_key "song_with_joysound_utasukis", "songs"
  add_foreign_key "songs", "display_artists"
  add_foreign_key "songs_karaoke_delivery_models", "karaoke_delivery_models"
  add_foreign_key "songs_karaoke_delivery_models", "songs"
  add_foreign_key "songs_original_songs", "songs"
end
