# frozen_string_literal: true

# 貼り付けた URL に付いてくる、アクセス計測用のクエリ（utm_source など）を落とす。
# 同じページを指す URL が別のものとして保存されるのを防ぐ。DAM の artistCode のように、ページを指すクエリは残す
module TrackingQuery
  PARAMETER = /\Autm_/i

  module_function

  def remove(url)
    # 計測用のクエリがない URL は、組み立て直さずそのまま返す
    return url unless url.match?(/[?&]utm_/i)

    address, fragment = url.split('#', 2)
    page, query = address.split('?', 2)
    kept = query.to_s.split('&').grep_v(PARAMETER).join('&')

    [[page, kept.presence].compact.join('?'), fragment].compact.join('#')
  end
end
