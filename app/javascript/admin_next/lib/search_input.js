// 一覧の検索窓の判断（DOM に触らない純粋な関数。IME の挙動はブラウザのテストで再現できないので、ここを node --test で固定する）

// 打ち終わってから送るまでの待ち時間
export const SEARCH_DELAY = 300

// 入力のたびに: 変換中は送らない（"wait"）、空にしたらすぐ全件へ戻す（"now"）、それ以外は少し待って送る（"later"）
export const inputAction = ({ composing, value }) => {
  if (composing) return "wait"
  if (value.trim() === "") return "now"
  return "later"
}

// Enter で: 変換を確定する Enter は送らない（"confirm"）。Safari は確定の Enter の前に compositionend を届けるので、
// 変換中のフラグに加えて isComposing と keyCode 229 も見る。それ以外の Enter はすぐ送る（"submit"）
export const enterAction = ({ key, composing, isComposing, keyCode }) => {
  if (key !== "Enter") return "ignore"
  if (composing || isComposing || keyCode === 229) return "confirm"
  return "submit"
}

// 一覧の条件を変えるボタンやページ送りの URL に、検索窓に打ってある語を入れ直す。語が変わったら、出す範囲は 1 ページ目に戻す
export const withQuery = (url, value) => {
  const query = value.trim()
  if ((url.searchParams.get("q") || "") === query) return url

  if (query) {
    url.searchParams.set("q", query)
  } else {
    url.searchParams.delete("q")
  }
  url.searchParams.delete("page")
  url.searchParams.delete("through")
  return url
}

// 結果の枠を作り直すと、キーボードで押したボタンも消えてフォーカスが body に落ちる。押したものと同じ印
// （チップ・種別・並べ替え・続きの出し方・前へ／次へ）の要素を探し直す。印がなければ（条件を外すボタンなど）表の枠か「条件を外す」へ。
// 前から順に試すセレクターを返す（並べ替えのボタンは表の枠の中にあるので、1 本にまとめると枠が先に当たる）
export const FOCUS_MARKS = ["data-admin-chip", "data-admin-segment", "data-admin-sort", "data-admin-paging", "rel"]
export const FOCUS_FALLBACK = '[role="region"], [data-admin-empty] button'

export const focusSelectors = (attributes) => {
  const name = FOCUS_MARKS.find((mark) => attributes[mark])
  if (!name) return [FOCUS_FALLBACK]

  const value = attributes[name].replace(/["\\]/g, "\\$&")
  return [`[${name}="${value}"]`, FOCUS_FALLBACK]
}
