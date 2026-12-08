class DisplayArtist < ApplicationRecord
  include ParallelProcessor

  has_many :display_artists_circles, -> { order(:created_at, :id) }, dependent: :destroy, inverse_of: :display_artist
  has_many :circles, through: :display_artists_circles
  has_many :songs, dependent: :destroy
  has_many :dam_songs, dependent: :destroy

  # 先頭の名前で決まるサークルを、登録と同じトランザクションで付ける。
  # has_many より下に書く（上に書くと、ここで付けたサークルを circles の自動保存がもう一度入れようとして、登録が失敗する）。
  # 登録のときの 1 回だけにする（更新のたびに付けると、手で外したサークルが戻る）
  after_create :link_leading_name_circle

  normalizes :url, with: ->(url) { TrackingQuery.remove(url) }

  scope :dam, -> { where(karaoke_type: "DAM") }
  scope :joysound, -> { where(karaoke_type: "JOYSOUND") }
  scope :music_post, -> { where(karaoke_type: "JOYSOUND(うたスキ)") }
  scope :name_reading_empty, -> { where(name_reading: "") }
  # 曲があるのにサークルが設定されていないアーティスト（手でサークルを設定する対象）
  scope :circle_missing_with_songs, lambda {
    where(id: Song.select(:display_artist_id)).where.not(id: DisplayArtistsCircle.select(:display_artist_id))
  }

  def self.fetch_joysound_artist(progress: nil)
    Scrapers::JoysoundArtistScraper.new.fetch_artist_readings(progress:)
  end

  def self.fill_joysound_artist_readings(progress: nil)
    fetch_joysound_artist(progress:)
  end

  def self.fill_dam_artist_readings(progress: nil)
    DamArtistUrl.fill_dam_artist_readings(progress:)
  end

  def self.fetch_joysound_music_post_artist(progress: nil)
    Scrapers::JoysoundArtistScraper.new.register_music_post_artists(progress:)
  end

  def self.register_joysound_music_post_artists(progress: nil)
    fetch_joysound_music_post_artist(progress:)
  end

  def self.progress_percentage(current, total)
    Scrapers::JoysoundArtistScraper.progress_percentage(current, total)
  end

  def self.joysound_artist_search_url(artist)
    Scrapers::JoysoundArtistScraper.search_url(artist)
  end

  def self.joysound_artist_search_no_data?(browser)
    Scrapers::JoysoundArtistScraper.search_no_data?(browser)
  end

  def self.joysound_artist_search_result_links(browser)
    Scrapers::JoysoundArtistScraper.search_result_links(browser)
  end

  def self.joysound_artist_search_result_name(link)
    Scrapers::JoysoundArtistScraper.search_result_name(link)
  end

  def self.joysound_artist_name_reading(browser, artist)
    Scrapers::JoysoundArtistScraper.name_reading(browser, artist)
  end

  def self.absolute_joysound_url(path)
    Scrapers::JoysoundArtistScraper.absolute_joysound_url(path)
  end

  # 取り込みや重複の整理で余ったアーティストを、自動で消してよいか（excluding_song_id は、これから消す曲）。
  # 手で付けたサークルがあれば残すので、曲がないだけで数える画面の「孤立」より狭い。
  # 登録のときに自動で付くサークルだけなら、付いていないのと同じに扱う（数えると、並列の取り込みで重なったアーティストが消えずに残る）
  def auto_deletable?(excluding_song_id: nil)
    songs.where.not(id: excluding_song_id).none? && dam_songs.none? && no_manual_circles?
  end

  private

  def link_leading_name_circle
    # 登録 1 件ごとの確かめなので、まとめて取り込むと同じ問い合わせが並ぶ。N+1 ではない
    NPlusOneDetection.pause do
      circle = LeadingNameCircle.circle_for(name)
      circles << circle if circle && circles.empty?
    end
  end

  def no_manual_circles?
    linked = circles.to_a
    linked.empty? || linked == [LeadingNameCircle.circle_for(name)]
  end
end
