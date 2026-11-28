import assert from "node:assert/strict"
import { test } from "node:test"
import { enterAction, inputAction, withQuery } from "../../../app/javascript/admin_next/lib/search_input.js"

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
  const url = new URL("http://example.test/admin/songs?q=old&filters%5Bkaraoke_type%5D=dam&page=3")
  withQuery(url, " 新しい語 ")
  assert.equal(url.searchParams.get("q"), "新しい語")
  assert.equal(url.searchParams.get("filters[karaoke_type]"), "dam")
  assert.equal(url.searchParams.has("page"), false)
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
