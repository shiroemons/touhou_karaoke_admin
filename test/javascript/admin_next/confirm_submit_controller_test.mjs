import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import { test } from "node:test"

// node は拡張子なしの import を解決できないので、ほかのテストと同じく、ソースの import を書き換えて読み込む。
// Stimulus の Controller は代役にする（ここで確かめるのは確認の流れだけ）
const originalDocument = globalThis.document
const dialog = {
  parts: { title: { textContent: "" }, detail: { textContent: "" }, ok: { textContent: "" } },
  listeners: [],
  returnValue: "",
  opened: false,
  querySelector(selector) {
    return { "[data-admin-confirm-title]": this.parts.title, "[data-admin-confirm-detail]": this.parts.detail, "[data-admin-confirm-ok]": this.parts.ok }[selector]
  },
  addEventListener(type, listener) { if (type === "close") this.listeners.push(listener) },
  showModal() { this.opened = true },
  close(value) { this.returnValue = value; this.listeners.splice(0).forEach((listener) => listener()) }
}
globalThis.document = { getElementById: (id) => (id === "admin-confirm" ? dialog : null) }

const confirmUrl = new URL("../../../app/javascript/admin_next/lib/confirm.js", import.meta.url).href
const source = await readFile(new URL("../../../app/javascript/admin_next/controllers/confirm_submit_controller.js", import.meta.url), "utf8")
const moduleSource = source
  .replace(/^import \{ Controller \} from "@hotwired\/stimulus"\n/, "class Controller {}\n")
  .replace('from "../lib/confirm"', `from "${confirmUrl}"`)
const { default: ConfirmSubmitController } = await import(`data:text/javascript;base64,${Buffer.from(moduleSource).toString("base64")}`)

test.after(() => {
  globalThis.document = originalDocument
})

// Stimulus の仕組みは使わず、submit だけを取り出して動かす
const build = () => {
  const controller = Object.create(ConfirmSubmitController.prototype)
  const submitted = []
  const form = { dataset: {}, requestSubmit: (submitter) => submitted.push(submitter) }
  controller.element = form
  return { controller, form, submitted }
}

const submitEvent = (form, submitter) => ({
  submitter,
  currentTarget: form,
  defaultPrevented: false,
  preventDefault() { this.defaultPrevented = true }
})

const settle = () => new Promise((resolve) => setImmediate(resolve))

test("確認の属性がないボタン（紐付けチェック）は、そのまま送る", async () => {
  const { controller, form, submitted } = build()
  const event = submitEvent(form, { dataset: {} })

  await controller.submit(event)

  assert.equal(event.defaultPrevented, false)
  assert.equal(dialog.opened, false)
  assert.deepEqual(submitted, [])
})

test("反映ボタンは送信を止めて確認し、実行を選ぶと同じボタンで送り直す。2 回目は確かめない", async () => {
  const { controller, form, submitted } = build()
  const submitter = { dataset: { turboConfirm: "反映しますか？", adminConfirmLabel: "反映する" } }
  const event = submitEvent(form, submitter)

  const pending = controller.submit(event)
  assert.equal(event.defaultPrevented, true)
  assert.equal(dialog.opened, true)
  assert.equal(dialog.parts.title.textContent, "反映しますか？")
  assert.equal(dialog.parts.ok.textContent, "反映する")

  dialog.close("confirm")
  await pending
  assert.deepEqual(submitted, [submitter])

  // 送り直しで届く 2 回目の submit は、確認せずに通す
  dialog.opened = false
  const resubmit = submitEvent(form, submitter)
  await controller.submit(resubmit)
  assert.equal(resubmit.defaultPrevented, false)
  assert.equal(dialog.opened, false)
})

test("キャンセルすると送らず、次の押下ではまた確認する", async () => {
  const { controller, form, submitted } = build()
  const submitter = { dataset: { turboConfirm: "反映しますか？" } }

  dialog.opened = false
  const pending = controller.submit(submitEvent(form, submitter))
  dialog.close("")
  await pending
  assert.deepEqual(submitted, [])

  dialog.opened = false
  const again = controller.submit(submitEvent(form, submitter))
  await settle()
  assert.equal(dialog.opened, true)
  dialog.close("confirm")
  await again
  assert.deepEqual(submitted, [submitter])
})

test("ボタンに確認の文がなければ、フォームに書いた文で確認する（書き出しの操作ページはボタンに書くが、フォームでも効く）", async () => {
  const { controller, form, submitted } = build()
  form.dataset.turboConfirm = "書き出しますか？"
  const submitter = { dataset: {} }
  const event = submitEvent(form, submitter)

  dialog.opened = false
  const pending = controller.submit(event)
  assert.equal(event.defaultPrevented, true)
  assert.equal(dialog.opened, true)
  assert.equal(dialog.parts.title.textContent, "書き出しますか？")

  dialog.close("confirm")
  await pending
  assert.deepEqual(submitted, [submitter])
})
