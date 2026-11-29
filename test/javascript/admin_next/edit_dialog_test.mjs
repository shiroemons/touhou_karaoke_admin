import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import { test } from "node:test"

// node は拡張子なしの import を解決できないので、ほかのテストと同じく、ソースの import を書き換えて読み込む。
// Stimulus の Controller・Turbo の visit・確認ダイアログ・フォームの値の読み取りは代役にする（ここで確かめるのは閉じ方の判断だけ）
const read = (path) => readFile(new URL(`../../../app/javascript/admin_next/${path}`, import.meta.url), "utf8")
const toUrl = (source) => `data:text/javascript;base64,${Buffer.from(source).toString("base64")}`

const libUrl = toUrl(await read("lib/edit_dialog.js"))
const { closesOnEscape, changedSince, DISCARD_MESSAGE, DISCARD_LABEL } = await import(libUrl)

const calls = { confirm: [], visit: [] }
let answer = true
globalThis.__editDialogTest = {
  confirmWithDialog: async (...args) => { calls.confirm.push(args); return answer },
  visit: (...args) => calls.visit.push(args),
  formValues: (form) => form.values
}
const controllerSource = (await read("controllers/edit_dialog_controller.js"))
  .replace(/^import \{ Controller \} from "@hotwired\/stimulus"\n/, "class Controller {}\n")
  .replace(/^import \{ visit \} from "@hotwired\/turbo"\n/m, "const visit = (...args) => globalThis.__editDialogTest.visit(...args)\n")
  .replace(/^import \{ confirmWithDialog \} from "..\/lib\/confirm"\n/m, "const confirmWithDialog = (...args) => globalThis.__editDialogTest.confirmWithDialog(...args)\n")
  .replace(/^import \{ formValues \} from "..\/bulk_edit\/leave_guard"\n/m, "const formValues = (form) => globalThis.__editDialogTest.formValues(form)\n")
  .replace('from "../lib/edit_dialog"', `from "${libUrl}"`)
const { default: EditDialogController } = await import(toUrl(controllerSource))

const originalDocument = globalThis.document
globalThis.document = { getElementById: (id) => (id === "admin-confirm" ? { id } : null) }
test.after(() => {
  globalThis.document = originalDocument
  delete globalThis.__editDialogTest
})

// Stimulus の仕組みは使わず、メソッドだけを取り出して動かす。form.values を書き換えると「入力が変わった」になる
const build = ({ withForm = true } = {}) => {
  const controller = Object.create(EditDialogController.prototype)
  const frame = {
    form: withForm ? { values: "開いたとき" } : null,
    children: [],
    attributes: { src: "/admin/songs/1/edit" },
    querySelector(selector) { return selector === "form" ? this.form : null },
    replaceChildren(...nodes) { this.children = nodes },
    removeAttribute(name) { delete this.attributes[name] }
  }
  const element = { open: false, showModal() { this.open = true }, close() { this.open = false } }
  const loading = { content: { cloneNode: () => "読み込み中の表示" } }
  Object.defineProperty(controller, "element", { value: element })
  Object.defineProperty(controller, "frameTarget", { value: frame })
  Object.defineProperty(controller, "loadingTarget", { value: loading })
  return { controller, frame, element }
}

const reset = () => {
  calls.confirm.length = 0
  calls.visit.length = 0
  answer = true
}

const keyEvent = (attributes) => ({
  key: "Escape", isComposing: false, keyCode: 27, defaultPrevented: false,
  preventDefault() { this.defaultPrevented = true },
  ...attributes
})

test("Escape だけがダイアログを閉じる。変換中の Escape（isComposing・keyCode 229）やほかのキーは閉じない", () => {
  assert.equal(closesOnEscape({ key: "Escape", isComposing: false, keyCode: 27 }), true)
  assert.equal(closesOnEscape({ key: "Escape", isComposing: true, keyCode: 27 }), false)
  // Safari は変換を終える keydown で isComposing を立てず、keyCode を 229 にする
  assert.equal(closesOnEscape({ key: "Escape", isComposing: false, keyCode: 229 }), false)
  assert.equal(closesOnEscape({ key: "Enter", isComposing: false, keyCode: 13 }), false)
  assert.equal(closesOnEscape({ key: "Esc", isComposing: false, keyCode: 27 }), false)
})

test("changedSince は、覚えた値と違うときだけ true。まだ覚えていない（読み込み中）ときは変えていない扱い", () => {
  assert.equal(changedSince("a", "a"), false)
  assert.equal(changedSince("a", "b"), true)
  assert.equal(changedSince(undefined, "b"), false)
  assert.equal(changedSince("", ""), false)
  assert.equal(changedSince("", "x"), true)
})

test("open は、枠の読み込みが始まったときだけ、読み込み中を出して開く", () => {
  reset()
  const { controller, frame, element } = build()

  controller.open({ target: { id: "form" } })
  assert.equal(element.open, false)
  assert.deepEqual(frame.children, [])

  controller.open({ target: frame })
  assert.equal(element.open, true)
  assert.deepEqual(frame.children, ["読み込み中の表示"])

  // 開いているダイアログを、もう一度 showModal しない（例外になる）
  let shown = 0
  element.showModal = () => { shown += 1 }
  controller.open({ target: frame })
  assert.equal(shown, 0)
})

test("remember は最初のフォームの値だけを覚え、422 の描き直しでは覚え直さない", () => {
  reset()
  const { controller, frame } = build()

  controller.remember()
  assert.equal(controller.initial, "開いたとき")

  frame.form.values = "入力中の値"
  controller.remember()
  assert.equal(controller.initial, "開いたとき")

  // フォームがない（読み込み中のまま）ときは何もしない
  const empty = build({ withForm: false })
  empty.controller.remember()
  assert.equal(empty.controller.initial, undefined)
})

test("close は、変えていなければ確認なしで閉じる", async () => {
  reset()
  const { controller, element } = build()
  element.open = true
  controller.remember()

  await controller.close()

  assert.equal(calls.confirm.length, 0)
  assert.equal(element.open, false)
})

test("close は、変えていれば確認する。やめると開いたまま、閉じると閉じる", async () => {
  reset()
  const { controller, frame, element } = build()
  element.open = true
  controller.remember()
  frame.form.values = "変えた値"

  answer = false
  await controller.close()
  assert.equal(calls.confirm.length, 1)
  assert.equal(calls.confirm[0][1], DISCARD_MESSAGE)
  assert.equal(calls.confirm[0][3].dataset.adminConfirmLabel, DISCARD_LABEL)
  assert.equal(element.open, true)

  answer = true
  await controller.close()
  assert.equal(calls.confirm.length, 2)
  assert.equal(element.open, false)
})

test("keydown は、Escape なら止めて閉じる要求を出す。変換中の Escape やほかのキーは触らない", async () => {
  reset()
  const { controller, frame, element } = build()
  element.open = true
  controller.remember()
  frame.form.values = "変えた値"
  answer = false

  const escape = keyEvent()
  controller.keydown(escape)
  assert.equal(escape.defaultPrevented, true)
  await new Promise((resolve) => setImmediate(resolve))
  assert.equal(calls.confirm.length, 1)
  assert.equal(element.open, true)

  for (const event of [keyEvent({ isComposing: true }), keyEvent({ keyCode: 229 }), keyEvent({ key: "a", keyCode: 65 })]) {
    controller.keydown(event)
    assert.equal(event.defaultPrevented, false)
  }
  assert.equal(calls.confirm.length, 1)
})

test("cancel は、変えていて止められる要求のときだけ止めて確かめる。止められない要求はそのまま閉じさせる", async () => {
  reset()
  const { controller, frame, element } = build()
  element.open = true
  controller.remember()

  const unchanged = { cancelable: true, defaultPrevented: false, preventDefault() { this.defaultPrevented = true } }
  controller.cancel(unchanged)
  assert.equal(unchanged.defaultPrevented, false)

  frame.form.values = "変えた値"
  const notCancelable = { cancelable: false, defaultPrevented: false, preventDefault() { this.defaultPrevented = true } }
  controller.cancel(notCancelable)
  assert.equal(notCancelable.defaultPrevented, false)
  assert.equal(calls.confirm.length, 0)

  answer = false
  const cancelable = { cancelable: true, defaultPrevented: false, preventDefault() { this.defaultPrevented = true } }
  controller.cancel(cancelable)
  assert.equal(cancelable.defaultPrevented, true)
  await new Promise((resolve) => setImmediate(resolve))
  assert.equal(calls.confirm.length, 1)
  assert.equal(element.open, true)
})

test("closeOnSave は、保存できたときだけ閉じる", () => {
  reset()
  const { controller, element } = build()
  element.open = true
  controller.remember()

  controller.closeOnSave({ detail: { success: false } })
  assert.equal(element.open, true)
  assert.equal(controller.initial, "開いたとき")

  controller.closeOnSave({ detail: { success: true } })
  assert.equal(element.open, false)
  assert.equal(controller.initial, undefined)
})

test("reset は、閉じたあとの中身と src を捨てる", () => {
  reset()
  const { controller, frame } = build()
  controller.remember()
  frame.children = ["フォーム"]

  controller.reset()

  assert.equal(controller.initial, undefined)
  assert.deepEqual(frame.children, [])
  assert.equal("src" in frame.attributes, false)
})

test("leaveOnMissing は、ダイアログを閉じて応答をページとして開く", () => {
  reset()
  const { controller, element } = build()
  element.open = true
  const visited = []
  const event = { defaultPrevented: false, preventDefault() { this.defaultPrevented = true }, detail: { response: "応答", visit: (response) => visited.push(response) } }

  controller.leaveOnMissing(event)

  assert.equal(event.defaultPrevented, true)
  assert.equal(element.open, false)
  assert.deepEqual(visited, ["応答"])
})

test("leaveOnRedirect は、リダイレクトされた応答だけをページとして開く", async () => {
  reset()
  const { controller, element } = build()
  element.open = true

  const plain = { defaultPrevented: false, preventDefault() { this.defaultPrevented = true }, detail: { fetchResponse: { redirected: false } } }
  controller.leaveOnRedirect(plain)
  assert.equal(plain.defaultPrevented, false)
  assert.equal(element.open, true)

  const redirected = {
    defaultPrevented: false,
    preventDefault() { this.defaultPrevented = true },
    detail: { fetchResponse: { redirected: true, location: "/admin", statusCode: 200, responseHTML: Promise.resolve("<html></html>") } }
  }
  controller.leaveOnRedirect(redirected)
  await new Promise((resolve) => setImmediate(resolve))

  assert.equal(redirected.defaultPrevented, true)
  assert.equal(element.open, false)
  assert.deepEqual(calls.visit, [["/admin", { response: { statusCode: 200, redirected: true, responseHTML: "<html></html>" } }]])
})
