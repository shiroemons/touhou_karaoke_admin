class Circle < ApplicationRecord
  NAME_MAX_LENGTH = 100
  WAVE_DASHES = /[~〜～∼]/

  has_many :display_artists_circles, -> { order(:created_at, :id) }, dependent: :destroy, inverse_of: :circle
  has_many :display_artists, through: :display_artists_circles

  has_many :songs, through: :display_artists

  # 保存する名前は空白だけ整える（全角の空白も 1 つにまとめる）。NFKC にはしない：「発熱巫女～ず」のような公式の表記が別の文字に変わる
  normalizes :name, with: ->(name) { name.squish }

  validates :name, presence: true, uniqueness: true, length: { maximum: NAME_MAX_LENGTH }
  # 表記だけが違う同じ名前（「IOSYS」と「ｉｏｓｙｓ」など）も止める。ピッカーだけでなく、サークルの追加・名前の変更でも効かせる。
  # 名前を変えない保存は止めない（もし既存のデータに重なりがあっても、ほかの列の更新はできる）
  validate :name_must_differ_from_same_name, if: :will_save_change_to_name?

  scope :deletion_candidates, -> { where.missing(:display_artists).where.missing(:songs) }

  delegate :count, to: :display_artists, prefix: true
  delegate :count, to: :songs, prefix: true

  class << self
    # 「同じ名前か」を見るためのキー。全角半角・大文字小文字・波線の文字・空白の違いを同じとみなす。
    # ひらがなとカタカナは同じとみなさない（別のサークルを止めすぎないため。候補には SearchTerms で出る）
    def same_name_key(name)
      name.to_s.unicode_normalize(:nfkc).downcase.gsub(WAVE_DASHES, '~').gsub(/[[:space:]]+/, '')
    end

    # キーが同じ既存のサークル（except_id は除く）。サークルは数百件なので、名前だけを読んで Ruby で比べる。
    # 数千件を超えて遅くなったら、キーを列に持って SQL で比べる
    def find_same_name(name, except_id: nil)
      key = same_name_key(name)
      return if key.empty?

      scope = except_id ? where.not(id: except_id) : all
      id = scope.pluck(:id, :name).find { |(_id, existing_name)| same_name_key(existing_name) == key }&.first
      find(id) if id
    end
  end

  def deletion_candidate?
    display_artists.empty? && songs.empty?
  end

  private

  def name_must_differ_from_same_name
    # 保存 1 件ごとの確かめなので、まとめて作ると同じ問い合わせが並ぶ（取り込み・新しいサークルを 2 つ以上足すとき）。N+1 ではない
    same = NPlusOneDetection.pause { self.class.find_same_name(name, except_id: id) }
    # 綴りまで同じなら uniqueness の「すでに存在します」に任せる
    return if same.nil? || same.name == name

    errors.add(:name, :same_name, existing: same.name)
  end
end
