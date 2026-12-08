# アーティスト名の先頭の名前から、サークルを決めるルール。
#
# カラオケの表記は「サークル名 feat.歌手名」のように先頭がサークルで、歌手の組み合わせごとに別のアーティストになる。
# 先頭の名前が、登録済みのサークルとちょうど同じ名前のときだけ決める（「サークル名なんとか」は別の名前なので拾わない）
class LeadingNameCircle
  Candidate = Data.define(:artist, :circle) do
    # 画面で選んだ組を指す値。サークルも入れる（アーティストだけだと、開いている間に当たるサークルが変わったとき、
    # 画面に出したものと違うサークルが付く）
    def id = "#{artist.id}:#{circle.id}"
  end

  # 先頭の名前と、その後ろ（歌手・共演など）の区切り。全角の括弧や「＆」は、NFKC で半角にそろえてから見る。
  # feat の前後は \b で見ない（日本語の文字も単語の一部とみなすので、「豚乙女feat.ランコ」で切れない）
  DELIMITER = %r{\s*(?:(?<![a-z])(?:feat|ft)(?![a-z])|[×&/(,、])}i

  # サークルのないアーティストと、付けるサークルの組。当たるサークルがないアーティストは入れない
  def self.candidates
    rule = new
    DisplayArtist.where.missing(:circles).order(:name, :karaoke_type, :id).filter_map do |artist|
      circle = rule.circle_for(artist.name)
      Candidate.new(artist:, circle:) if circle
    end
  end

  # サークルは先に全部読む（アーティストごとに引かない）
  def initialize
    @circles = Circle.all.index_by { |circle| Circle.same_name_key(circle.name) }
  end

  # 当たるサークル。登録されていなければ nil（サークルは作らない）
  def circle_for(artist_name)
    leading_names(artist_name).each do |name|
      circle = @circles[Circle.same_name_key(name)]
      return circle if circle
    end
    nil
  end

  private

  # 区切りの前までの名前を、長い順に。名前に区切りの入ったサークル（「COOL&CREATE」など）を、途中で切った名前より先に見る
  def leading_names(artist_name)
    name = artist_name.to_s.unicode_normalize(:nfkc)
    ends = name.enum_for(:scan, DELIMITER).map { Regexp.last_match.begin(0) }
    [name, *ends.reverse.map { |index| name[0, index] }]
  end
end
