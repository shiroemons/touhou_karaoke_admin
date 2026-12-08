import assert from "node:assert/strict"
import { test } from "node:test"
import { FOCUS_FALLBACK, enterAction, focusSelectors, inputAction, withQuery } from "../../../app/javascript/admin_next/lib/search_input.js"

test("変換中の入力では送らない", () => {
  assert.equal(inputAction({ composing: true, value: "とうほう" }), "wait")
})

test("空にしたらすぐ全件へ戻し、それ以外は少し待って送る", () => {
  assert.equal(inputAction({ composing: false, value: "  " }), "now")
  assert.equal(inputAction({ composing: false, value: "東方" }), "later")
})

test("変換を確定する Enter では送らない（Safari の順序の癖も含む）", () => {
  assert.equal(enterAction({ key: "Enter", composing: true, isComposing: false, keyCode: 13 }), "confirm")
  assert.equal(enterAction({ key: "Enter", composing: false, isComposing: true, keyCode: 13 }), "confirm")
  // compositionend が先に届いたあとの確定の Enter
  assert.equal(enterAction({ key: "Enter", composing: false, isComposing: false, keyCode: 229 }), "confirm")
})

test("確定したあとの Enter はすぐ送り、ほかのキーは扱わない", () => {
  assert.equal(enterAction({ key: "Enter", composing: false, isComposing: false, keyCode: 13 }), "submit")
  assert.equal(enterAction({ key: "a", composing: false, isComposing: false, keyCode: 65 }), "ignore")
})

test("条件を変えるボタンの行き先に、打ってある語を入れ直し、語が変わったらページを 1 に戻す", () => {
  const url = new URL("http://example.test/admin/songs?q=old&filters%5Bkaraoke_type%5D=dam&page=3&through=5")
  withQuery(url, " 新しい語 ")
  assert.equal(url.searchParams.get("q"), "新しい語")
  assert.equal(url.searchParams.get("filters[karaoke_type]"), "dam")
  assert.equal(url.searchParams.has("page"), false)
  assert.equal(url.searchParams.has("through"), false)
})

test("語が同じならページは保ち、空なら q を外す", () => {
  const same = new URL("http://example.test/admin/songs?q=%E6%9D%B1%E6%96%B9&page=2")
  withQuery(same, "東方")
  assert.equal(same.searchParams.get("page"), "2")

  const cleared = new URL("http://example.test/admin/songs?q=old&page=2")
  withQuery(cleared, "")
  assert.equal(cleared.searchParams.has("q"), false)
  assert.equal(cleared.searchParams.has("page"), false)
})

test("枠を作り直したあとは、押したものと同じ印の要素へフォーカスを戻し、なければ表の枠へ", () => {
  assert.deepEqual(focusSelectors({ "data-admin-chip": "原曲未紐付け" }), ['[data-admin-chip="原曲未紐付け"]', FOCUS_FALLBACK])
  assert.deepEqual(focusSelectors({ "data-admin-sort": "title", rel: null }), ['[data-admin-sort="title"]', FOCUS_FALLBACK])
  assert.deepEqual(focusSelectors({ rel: "next" }), ['[rel="next"]', FOCUS_FALLBACK])
  // 条件を外すボタンなど、印のないものは表の枠（0 件なら「条件を外す」）へ
  assert.deepEqual(focusSelectors({ "data-admin-chip": null }), [FOCUS_FALLBACK])
})

test("印の値の引用符はセレクターの中でエスケープする", () => {
  assert.deepEqual(focusSelectors({ "data-admin-chip": 'a"b' }), ['[data-admin-chip="a\\"b"]', FOCUS_FALLBACK])
})
