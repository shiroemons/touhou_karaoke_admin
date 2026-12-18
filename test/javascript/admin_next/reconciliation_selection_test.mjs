import assert from "node:assert/strict"
import { test } from "node:test"
import { applyOriginalSelection, highConfidence, selectedUrlCount, selectionState } from "../../../app/javascript/admin_next/bulk_edit/reconciliation_selection.js"

const item = (batchItem, checked, ids) => ({ dataset: { batchItem, ids }, checked })

test("原曲を選び直したときに解除と再選択を反映し、新しい曲だけを追加する", () => {
  const existing = new Map([["001", { checked: true }], ["002", { checked: false }]])
  const choices = [
    { value: "001", checked: false },
    { value: "002", checked: true },
    { value: "003", checked: true },
    { value: "004", checked: false }
  ]
  assert.deepEqual(applyOriginalSelection(existing, choices), [choices[2]])
  assert.equal(existing.get("001").checked, false)
  assert.equal(existing.get("002").checked, true)
})

test("選択曲の空欄に追加できるURLだけをサービス別に数える", () => {
  const items = [
    { checked: true, dataset: { batchUrls: "youtube_url spotify_url" } },
    { checked: true, dataset: { batchUrls: "youtube_url" } },
    { checked: true, dataset: { batchUrls: "" } },
    { checked: false, dataset: { batchUrls: "spotify_url" } }
  ]
  assert.equal(selectedUrlCount(items, ["youtube_url", "spotify_url"]), 3)
  assert.equal(selectedUrlCount(items, ["spotify_url"]), 1)
  assert.equal(selectedUrlCount(items, []), 0)
  items[0].dataset.adjustedUrls = "0"
  assert.equal(selectedUrlCount(items, ["youtube_url", "spotify_url"]), 1)
  items[0].dataset.adjustedUrls = "1"
  assert.equal(selectedUrlCount(items, []), 1)
  items[0].checked = false
  assert.equal(selectedUrlCount(items, ["spotify_url"]), 0)
})

test("信頼度が高い曲だけを選ぶと要確認と参考候補は外れる", () => {
  const items = [item("high", false), item("review", true), item("reference", true), item("reference", false)]
  assert.deepEqual(items.map(highConfidence), [true, false, false, false])
})

test("参考候補も含めてページ全体の選択状態を判定する", () => {
  const items = [item("high", false), item("review", true), item("reference", true)]
  assert.equal(selectionState(items).count, 2)
  assert.ok(selectionState(items).partial)
  items[0].checked = true
  assert.ok(selectionState(items).all)
  assert.equal(selectionState(items).partial, false)
  assert.ok(selectionState([items[2]]).all)
  items[2].checked = false
  assert.ok(selectionState(items).partial)
  assert.equal(selectionState(items).all, false)
  assert.equal(selectionState([]).all, false)
})

test("選択中の組に含まれる両機種を把握し、解除した組を残さない", () => {
  const items = [item("high", true, "a b"), item("review", false, "a c")]
  assert.deepEqual([...selectionState(items).occupied], ["a", "b"])
  items[0].checked = false
  assert.equal(selectionState(items).occupied.size, 0)
})
