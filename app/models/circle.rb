class Circle < ApplicationRecord
  NAME_MAX_LENGTH = 100
  WAVE_DASHES = /[~〜～∼]/

  has_many :display_artists_circles, -> { order(:created_at, :id) }, dependent: :destroy, inverse_of: :circle
  has_many :display_artists, through: :display_artists_circles

  has_many :songs, through: :display_artists

  # 保存する名前は空白だけ整える（全角の空白も 1 つにまとめる）。NFKC にはしない：「発熱巫女～ず」のような公式の表記が別の文字に変わる
  normalizes :name, with: ->(name) { name.squish }

  validates :name, presence: true, uniqueness: true, length: { maximum: NAME_MAX_LENGTH }

  scope :deletion_candidates, -> { where.missing(:display_artists).where.missing(:songs) }

  delegate :count, to: :display_artists, prefix: true
  delegate :count, to: :songs, prefix: true

  class << self
    # 「同じ名前か」を見るためのキー。全角半角・大文字小文字・波線の文字・空白の違いを同じとみなす。
    # ひらがなとカタカナは同じとみなさない（別のサークルを止めすぎないため。候補には SearchTerms で出る）
    def same_name_key(name)
      name.to_s.unicode_normalize(:nfkc).downcase.gsub(WAVE_DASHES, '~').gsub(/[[:space:]]+/, '')
    end

    # キーが同じ既存のサークル。サークルは数百件なので、名前だけを読んで比べる
    def find_same_name(name)
      key = same_name_key(name)
      return if key.empty?

      id = pluck(:id, :name).find { |(_id, existing_name)| same_name_key(existing_name) == key }&.first
      find(id) if id
    end
  end

  def deletion_candidate?
    display_artists.empty? && songs.empty?
  end
end
