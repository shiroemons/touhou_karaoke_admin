import assert from "node:assert/strict"
import { test } from "node:test"
import { shouldFocusSearch } from "../../../app/javascript/admin_next/lib/keyboard.js"

const keydown = (overrides = {}) => ({ key: "/", defaultPrevented: false, ctrlKey: false, metaKey: false, altKey: false, isComposing: false, target: { tagName: "BODY" }, ...overrides })

test("ページ上の「/」で検索窓に移る", () => {
  assert.equal(shouldFocusSearch(keydown()), true)
})

test("入力欄・テキストエリア・セレクト・編集可能な要素では「/」を奪わない", () => {
  for (const tagName of ["INPUT", "TEXTAREA", "SELECT"]) {
    assert.equal(shouldFocusSearch(keydown({ target: { tagName } })), false, tagName)
  }
  assert.equal(shouldFocusSearch(keydown({ target: { tagName: "DIV", isContentEditable: true } })), false)
})

test("修飾キー付き・変換中・既に処理済みの押下では移らない", () => {
  assert.equal(shouldFocusSearch(keydown({ ctrlKey: true })), false)
  assert.equal(shouldFocusSearch(keydown({ metaKey: true })), false)
  assert.equal(shouldFocusSearch(keydown({ isComposing: true })), false)
  assert.equal(shouldFocusSearch(keydown({ defaultPrevented: true })), false)
  assert.equal(shouldFocusSearch(keydown({ key: "a" })), false)
})
