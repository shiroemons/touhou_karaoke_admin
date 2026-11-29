import assert from "node:assert/strict"
import { test } from "node:test"
import { circleNameKey } from "../../../app/javascript/admin_next/lib/circle_name_key.js"

// サーバーの Circle.same_name_key と同じ規則（test/models/circle_test.rb と同じ例）
test("width, case, wave dashes and spaces make the same key", () => {
  assert.equal(circleNameKey("ＹＥＫ Project"), circleNameKey("YEKproject"))
  assert.equal(circleNameKey("発熱巫女~ず"), circleNameKey("発熱巫女～ず"))
  assert.equal(circleNameKey("発熱巫女〜ず"), circleNameKey("発熱巫女～ず"))
  assert.equal(circleNameKey("　"), "")
  assert.equal(circleNameKey(undefined), "")
})

test("hiragana and katakana stay different names", () => {
  assert.notEqual(circleNameKey("しろくろ"), circleNameKey("シロクロ"))
})
