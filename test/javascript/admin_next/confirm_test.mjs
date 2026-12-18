import assert from "node:assert/strict"
import { test } from "node:test"
import { addLightDismissFallback, confirmWithDialog } from "../../../app/javascript/admin_next/lib/confirm.js"

// <dialog> の代わり。showModal で開き、close(value) で選んだボタンの value を returnValue に入れて閉じる
const fakeDialog = () => {
  const parts = { title: { textContent: "" }, detail: { textContent: "" }, ok: { textContent: "" } }
  const listeners = []
  return {
    parts,
    returnValue: "stale",
    opened: false,
    querySelector(selector) {
      return { "[data-admin-confirm-title]": parts.title, "[data-admin-confirm-detail]": parts.detail, "[data-admin-confirm-ok]": parts.ok }[selector]
    },
    addEventListener(type, listener) { if (type === "close") listeners.push(listener) },
    showModal() { this.opened = true },
    close(value) { this.returnValue = value; listeners.splice(0).forEach((listener) => listener()) }
  }
}

test("一括反映をキャンセルして直後に一覧に戻る確認を開いても前の操作を確定しない", async () => {
  const dialog = fakeDialog()
  const apply = confirmWithDialog(dialog, "反映しますか？")
  dialog.open = true
  assert.equal(await confirmWithDialog(dialog, "二重送信"), false)
  dialog.open = false
  const reselect = confirmWithDialog(dialog, "一覧に戻りますか？")
  assert.equal(dialog.parts.title.textContent, "反映しますか？")
  dialog.close("cancel")
  assert.equal(await apply, false)
  assert.equal(dialog.parts.title.textContent, "一覧に戻りますか？")
  dialog.close("confirm")
  assert.equal(await reselect, true)
})

test("押したボタンの文面でダイアログを開き、実行を選ぶと true", async () => {
  const dialog = fakeDialog()
  const submitter = { dataset: { adminConfirmDetail: "外部サイトにアクセスします。" } }

  const answer = confirmWithDialog(dialog, "全体更新を実行しますか？", { dataset: {} }, submitter)
  assert.equal(dialog.opened, true)
  assert.equal(dialog.parts.title.textContent, "全体更新を実行しますか？")
  assert.equal(dialog.parts.detail.textContent, "外部サイトにアクセスします。")
  assert.equal(dialog.parts.ok.textContent, "実行する")

  dialog.close("confirm")
  assert.equal(await answer, true)
  assert.equal(dialog.returnValue, "")
})

test("キャンセルや Esc（returnValue が空）で閉じると false。前回の値は持ち越さない", async () => {
  const dialog = fakeDialog()

  const cancelled = confirmWithDialog(dialog, "削除しますか？", { dataset: { adminConfirmLabel: "削除する" } }, null)
  assert.equal(dialog.parts.ok.textContent, "削除する")
  dialog.close("cancel")
  assert.equal(await cancelled, false)

  const dismissed = confirmWithDialog(dialog, "削除しますか？", { dataset: {} }, null)
  dialog.close("")
  assert.equal(await dismissed, false)
})

test("「プレビューのみ」にチェックがあるときだけ、見出しと本文をプレビューの文に替える", async () => {
  const dialog = fakeDialog()
  const checkbox = { checked: true, dataset: { adminConfirmPreview: "プレビューだけを実行します（削除せず対象を確認する）。実行しますか？", adminConfirmPreviewDetail: "DBは変更しません。" } }
  const form = { dataset: {}, querySelector: (selector) => (selector === "[data-admin-confirm-preview]:checked" && checkbox.checked ? checkbox : null) }

  const submitter = { dataset: { adminConfirmDetail: "楽曲が紐づいていないアーティストを削除します。" } }
  const preview = confirmWithDialog(dialog, "孤立アーティストを削除します。実行しますか？", form, submitter)
  assert.equal(dialog.parts.title.textContent, "プレビューだけを実行します（削除せず対象を確認する）。実行しますか？")
  assert.equal(dialog.parts.detail.textContent, "DBは変更しません。")
  dialog.close("cancel")
  await preview

  checkbox.checked = false
  const real = confirmWithDialog(dialog, "孤立アーティストを削除します。実行しますか？", form, submitter)
  assert.equal(dialog.parts.title.textContent, "孤立アーティストを削除します。実行しますか？")
  assert.equal(dialog.parts.detail.textContent, "楽曲が紐づいていないアーティストを削除します。")
  dialog.close("cancel")
  await real
})

test("ダイアログがない画面では、ブラウザの confirm にまかせる", async () => {
  globalThis.window = { confirm: (message) => message === "続けますか？" }
  try {
    assert.equal(await confirmWithDialog(null, "続けますか？"), true)
  } finally {
    delete globalThis.window
  }
})

test("closedby に対応していないブラウザでは、外で押して外で離したときだけ閉じる（1 回だけ付ける）", () => {
  const listeners = { pointerdown: [], click: [] }
  let closed = 0
  const dialog = {
    addEventListener(type, listener) { listeners[type]?.push(listener) },
    getBoundingClientRect: () => ({ top: 100, bottom: 300, left: 100, right: 500 }),
    close() { closed += 1 }
  }
  const press = (down, up) => {
    listeners.pointerdown[0]({ target: down.target ?? dialog, clientX: down.x, clientY: down.y })
    listeners.click[0]({ target: up.target ?? dialog, clientX: up.x, clientY: up.y })
  }
  const outside = { x: 600, y: 50 }
  const padding = { x: 200, y: 200 }
  const child = { target: { inside: true }, x: 200, y: 200 }

  addLightDismissFallback(dialog, true)
  assert.equal(listeners.click.length, 0)

  addLightDismissFallback(dialog, false)
  addLightDismissFallback(dialog, false)
  assert.equal(listeners.click.length, 1)
  assert.equal(listeners.pointerdown.length, 1)

  press(child, child)
  press(padding, padding)
  assert.equal(closed, 0, "中身や枠の余白を押しても閉じない")

  // 中で押して外で離すと、click の target は dialog になり座標は外になる。文面を選んでいただけなので閉じない
  press(child, outside)
  press(padding, outside)
  assert.equal(closed, 0, "中で押して外で離しても閉じない")

  press(outside, outside)
  assert.equal(closed, 1)
})
