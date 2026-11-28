import assert from "node:assert/strict"
import { test } from "node:test"
import { progressStep } from "../../../app/javascript/admin_next/lib/progress.js"

test("待機中・実行中は読み直しを続ける", () => {
  for (const state of ["pending", "queued", "running"]) assert.equal(progressStep(state), "poll", state)
})

test("完了・一部失敗・失敗は、画面を読み直して結果を出す", () => {
  for (const state of ["completed", "partial", "failed"]) assert.equal(progressStep(state), "finish", state)
})

test("状態不明や値がないときは、読み直しも画面の読み直しもしない", () => {
  for (const state of ["unknown", undefined, ""]) assert.equal(progressStep(state), "stop", String(state))
})
