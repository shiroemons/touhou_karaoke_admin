class JoysoundMusicPost < ApplicationRecord
  validates :title, presence: true
  validates :artist, presence: true
  validates :producer, presence: true
  validates :delivery_deadline_on, presence: true
  validates :url, presence: true
  # Existing data can contain duplicates; keep this application guard until a non-destructive cleanup is complete.
  # rubocop:disable-next Rails/UniqueValidationWithoutIndex
  validates :url, uniqueness: true

  # 配信曲への登録済みは、JoysoundMusicPostPrioritizer と同じく、うたスキの配信曲との JOYSOUND URL 一致で判定する。
  # JOYSOUND URL がまだ紐付いていないものは登録しようがないため、未登録とは分けて数える
  scope :registered, -> { where(registered_song_exists) }
  scope :unregistered, -> { where.not(joysound_url: '').where.not(registered_song_exists) }
  scope :missing_joysound_url, -> { where(joysound_url: '') }

  def self.registered_song_exists
    Song.music_post.where(Song.arel_table[:url].eq(arel_table[:joysound_url])).arel.exists
  end

  def self.ransackable_attributes(_auth_object = nil)
    %w[artist title]
  end

  def self.fetch_music_post(progress: nil)
    JoysoundMusicPostFetcher.fetch_music_post(progress:)
  end

  def self.fetch_music_post_entries(progress: nil)
    fetch_music_post(progress:)
  end

  def self.fetch_music_post_song_joysound_url(progress: nil)
    JoysoundMusicPostFetcher.fetch_music_post_song_joysound_url(progress:)
  end

  def self.link_music_posts_to_joysound_urls(progress: nil)
    fetch_music_post_song_joysound_url(progress:)
  end

  def self.music_post_parser(url, progress: nil, progress_range: 8..96, label: "ミュージックポストを取得しています")
    JoysoundMusicPostFetcher.music_post_parser(url, progress:, progress_range:, label:)
  end

  def self.progress_percentage(current, total)
    JoysoundMusicPostFetcher.progress_percentage(current, total)
  end

  def self.unknown_page_progress(page, item_index, item_count, progress_range)
    JoysoundMusicPostFetcher.unknown_page_progress(page, item_index, item_count, progress_range)
  end

  def self.joysound_song_links(browser)
    JoysoundMusicPostFetcher.joysound_song_links(browser)
  end

  def self.joysound_song_link_title(link)
    JoysoundMusicPostFetcher.joysound_song_link_title(link)
  end

  def self.joysound_artist_next_song_list_link(browser)
    JoysoundMusicPostFetcher.joysound_artist_next_song_list_link(browser)
  end

  def self.absolute_joysound_url(path)
    JoysoundMusicPostFetcher.absolute_joysound_url(path)
  end
end
