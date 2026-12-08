# アーティスト名の先頭の名前から、サークルを決めるルール。
#
# カラオケの表記は「東方LostWord feat.歌手名」のように先頭が共通で、歌手の組み合わせごとに別のアーティストになる。
# 先頭の名前がちょうど NAMES のどれかのときだけ決める（「東方LostWordなんとか」は別の名前なので拾わない）
class LeadingNameCircle
  NAMES = %w[東方LostWord].freeze
  # 先頭の名前と、その後ろ（歌手・共演など）の区切り。全角の括弧や「＆」は、NFKC で半角にそろえてから見る
  DELIMITER = %r{\s*(?:\b(?:feat|ft)\b|[×&/(,、])}i

  class << self
    # 先頭の名前に当たる NAMES の名前。なければ nil
    def name_for(artist_name)
      leading_name = artist_name.to_s.unicode_normalize(:nfkc).split(DELIMITER, 2).first
      key = Circle.same_name_key(leading_name)
      NAMES.find { |name| Circle.same_name_key(name) == key }
    end

    # 当たる名前のサークル。登録されていなければ nil（サークルは作らない）
    def circle_for(artist_name)
      name = name_for(artist_name)
      Circle.find_same_name(name) if name
    end
  end
end
