import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import { test } from "node:test"

// node は拡張子なしの import を解決できないので、ほかのテストと同じく、ソースの import を書き換えて読み込む。
// Stimulus の Controller・Turbo の visit・確認ダイアログ・フォームの値の読み取り（FormData）は代役にする（ここで確かめるのは閉じ方の判断だけ）
const read = (path) => readFile(new URL(`../../../app/javascript/admin_next/${path}`, import.meta.url), "utf8")
const toUrl = (source) => `data:text/javascript;base64,${Buffer.from(source).toString("base64")}`

const libUrl = toUrl(await read("lib/edit_dialog.js"))
const { closesOnEscape, composingEscape, changedSince, comparableValues, DISCARD_MESSAGE, DISCARD_LABEL } = await import(libUrl)

const calls = { confirm: [], visit: [] }
let answer = true
globalThis.__editDialogTest = {
  confirmWithDialog: async (...args) => { calls.confirm.push(args); return answer },
  visit: (...args) => calls.visit.push(args)
}
const controllerSource = (await read("controllers/edit_dialog_controller.js"))
  .replace(/^import \{ Controller \} from "@hotwired\/stimulus"\n/, "class Controller {}\n")
  .replace(/^import \{ visit \} from "@hotwired\/turbo"\n/m, "const visit = (...args) => globalThis.__editDialogTest.visit(...args)\n")
  .replace(/^import \{ confirmWithDialog \} from "..\/lib\/confirm"\n/m, "const confirmWithDialog = (...args) => globalThis.__editDialogTest.confirmWithDialog(...args)\n")
  .replace('from "../lib/edit_dialog"', `from "${libUrl}"`)
const { default: EditDialogController } = await import(toUrl(controllerSource))

// new FormData(form) の代役。form.values を 1 つの項目の値として返す（form.values を書き換えると「入力が変わった」になる）
const originalFormData = globalThis.FormData
globalThis.FormData = class { constructor(form) { this.entries = [["field", form.values]] } [Symbol.iterator]() { return this.entries[Symbol.iterator]() } }
// 覚える値は comparableValues の文字列なので、期待値も同じ作り方で作る
const snapshot = (value) => comparableValues([["field", value]])

const originalDocument = globalThis.document
globalThis.document = { getElementById: (id) => (id === "admin-confirm" ? { id } : null) }
test.after(() => {
  globalThis.document = originalDocument
  globalThis.FormData = originalFormData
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
  const closers = [{ disabled: false }, { disabled: false }]
  const element = { open: false, showModal() { this.open = true }, close() { this.open = false } }
  const loading = { content: { cloneNode: () => "読み込み中の表示" } }
  Object.defineProperty(controller, "element", { value: element })
  Object.defineProperty(controller, "frameTarget", { value: frame })
  Object.defineProperty(controller, "loadingTarget", { value: loading })
  Object.defineProperty(controller, "closerTargets", { value: closers })
  return { controller, frame, element, closers }
}

// turbo:before-frame-render の代役。newFrame は描く前の枠（ここでは画面の枠の代役をそのまま渡す）
const rendered = (newFrame) => ({ detail: { newFrame } })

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

test("comparableValues は authenticity_token だけを外し、値を文字列にする（描き直しのたびに変わるので、比べると「変えた」になる）", () => {
  const file = { toString: () => "ファイル" }
  assert.equal(
    comparableValues([["authenticity_token", "a"], ["song[title]", "曲"], ["song[no]", 1], ["file", file]]),
    JSON.stringify([["song[title]", "曲"], ["song[no]", "1"], ["file", "ファイル"]])
  )
  assert.equal(comparableValues([["authenticity_token", "a"]]), comparableValues([["authenticity_token", "b"]]))
  assert.notEqual(comparableValues([["name", "a"]]), comparableValues([["name", "b"]]))
})

test("closesOnEscape は、中の部品が先に止めた Escape（defaultPrevented）では閉じない", () => {
  assert.equal(closesOnEscape({ key: "Escape", isComposing: false, keyCode: 27, defaultPrevented: true }), false)
  assert.equal(closesOnEscape({ key: "Escape", isComposing: false, keyCode: 27, defaultPrevented: false }), true)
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

  controller.remember(rendered(controller.frameTarget))
  assert.equal(controller.initial, snapshot("開いたとき"))

  frame.form.values = "入力中の値"
  controller.remember(rendered(controller.frameTarget))
  assert.equal(controller.initial, snapshot("開いたとき"))

  // 描く枠にフォームがない（エラーのページなど）ときは何もしない
  const empty = build({ withForm: false })
  empty.controller.remember(rendered(empty.frame))
  assert.equal(empty.controller.initial, undefined)
})

test("remember は、描く前のサーバーが返したままのフォーム（newFrame）から覚える。描いてから frame-load までに打った値は覚えない", () => {
  reset()
  const { controller, frame } = build()
  // 画面の枠では、もう打ち始めている
  frame.form.values = "描いた直後に打った値"

  controller.remember(rendered({ querySelector: (selector) => (selector === "form" ? { values: "サーバーの値" } : null) }))

  assert.equal(controller.initial, snapshot("サーバーの値"))
})

test("close は、変えていなければ確認なしで閉じる", async () => {
  reset()
  const { controller, element } = build()
  element.open = true
  controller.remember(rendered(controller.frameTarget))

  await controller.close()

  assert.equal(calls.confirm.length, 0)
  assert.equal(element.open, false)
})

test("close は、変えていれば確認する。やめると開いたまま、閉じると閉じる", async () => {
  reset()
  const { controller, frame, element } = build()
  element.open = true
  controller.remember(rendered(controller.frameTarget))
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

test("keydown は、Escape なら止めて閉じる要求を出す。ほかのキーは触らない", async () => {
  reset()
  const { controller, frame, element } = build()
  element.open = true
  controller.remember(rendered(controller.frameTarget))
  frame.form.values = "変えた値"
  answer = false

  const escape = keyEvent()
  controller.keydown(escape)
  assert.equal(escape.defaultPrevented, true)
  await new Promise((resolve) => setImmediate(resolve))
  assert.equal(calls.confirm.length, 1)
  assert.equal(element.open, true)

  const other = keyEvent({ key: "a", keyCode: 65 })
  controller.keydown(other)
  assert.equal(other.defaultPrevented, false)
  assert.equal(calls.confirm.length, 1)
})

// Chrome は keyCode 27 のまま届いた変換中の Esc を、変換を確定してから閉じる要求（cancel）にする。
// 止めないと、確定した文字で「変えた」になり、変換を取り消したつもりが「閉じますか？」と聞かれる
test("keydown は、変換中の Escape を止めてブラウザの閉じる要求にさせず、自分でも閉じない・確かめない", async () => {
  reset()
  const { controller, frame, element } = build()
  element.open = true
  controller.remember(rendered(controller.frameTarget))
  frame.form.values = "変換中の値"

  for (const event of [keyEvent({ isComposing: true }), keyEvent({ keyCode: 229 }), keyEvent({ isComposing: true, keyCode: 229 })]) {
    controller.keydown(event)
    assert.equal(event.defaultPrevented, true)
  }
  await new Promise((resolve) => setImmediate(resolve))
  assert.equal(calls.confirm.length, 0)
  assert.equal(element.open, true)
})

test("composingEscape は、変換中（isComposing・keyCode 229）の Escape だけ。ほかのキーや変換していない Escape は違う", () => {
  assert.equal(composingEscape({ key: "Escape", isComposing: true, keyCode: 27 }), true)
  assert.equal(composingEscape({ key: "Escape", isComposing: false, keyCode: 229 }), true)
  assert.equal(composingEscape({ key: "Escape", isComposing: false, keyCode: 27 }), false)
  assert.equal(composingEscape({ key: "Enter", isComposing: true, keyCode: 229 }), false)
})

test("cancel は、変えていて止められる要求のときだけ止めて確かめる。止められない要求はそのまま閉じさせる", async () => {
  reset()
  const { controller, frame, element } = build()
  element.open = true
  controller.remember(rendered(controller.frameTarget))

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

test("submitEnded は、保存できたときだけ閉じる", () => {
  reset()
  const { controller, element } = build()
  element.open = true
  controller.remember(rendered(controller.frameTarget))

  controller.submitEnded({ detail: { success: false } })
  assert.equal(element.open, true)
  assert.equal(controller.initial, snapshot("開いたとき"))

  controller.submitEnded({ target: { hasAttribute: name => name === "data-dialog-preview" }, detail: { success: true } })
  assert.equal(element.open, true)
  assert.equal(controller.initial, snapshot("開いたとき"))

  controller.submitEnded({ target: { hasAttribute: () => false }, detail: { success: true } })
  assert.equal(element.open, false)
  assert.equal(controller.initial, undefined)
})

test("reset は、閉じたあとの中身と src を捨てる", () => {
  reset()
  const { controller, frame } = build()
  controller.remember(rendered(controller.frameTarget))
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

const preventable = (extra = {}) => ({ cancelable: true, defaultPrevented: false, preventDefault() { this.defaultPrevented = true }, ...extra })

test("submitStarted のあとは、close で閉じず確認も出さない。closer は disabled になり、submitEnded で戻る", async () => {
  reset()
  const { controller, frame, element, closers } = build()
  element.open = true
  controller.remember(rendered(controller.frameTarget))
  frame.form.values = "変えた値"

  controller.submitStarted()
  assert.deepEqual(closers.map((closer) => closer.disabled), [true, true])
  await controller.close()
  assert.equal(calls.confirm.length, 0)
  assert.equal(element.open, true)

  controller.submitEnded({ detail: { success: false } })
  assert.deepEqual(closers.map((closer) => closer.disabled), [false, false])
})

test("cancel は、保存を送っている間は、変えていなくても止める", () => {
  reset()
  const { controller, element } = build()
  element.open = true
  controller.remember(rendered(controller.frameTarget))

  const before = preventable()
  controller.cancel(before)
  assert.equal(before.defaultPrevented, false)

  controller.submitStarted()
  const during = preventable()
  controller.cancel(during)
  assert.equal(during.defaultPrevented, true)
  assert.equal(element.open, true)
})

test("open と reset は、送っている印を下ろし、closer を戻す", () => {
  reset()
  const { controller, frame, element, closers } = build()

  controller.submitStarted()
  controller.open({ target: frame })
  assert.equal(controller.submitting, false)
  assert.deepEqual(closers.map((closer) => closer.disabled), [false, false])

  controller.submitStarted()
  element.close()
  controller.reset()
  assert.equal(controller.submitting, false)
  assert.deepEqual(closers.map((closer) => closer.disabled), [false, false])
})

test("reset は、close の知らせが届く前に開き直していたら、中身を消さない", () => {
  reset()
  const { controller, frame } = build()
  controller.open({ target: frame })
  frame.replaceChildren = () => assert.fail("開いているダイアログの中身を消した")
  frame.removeAttribute = () => assert.fail("開いているダイアログの src を外した")

  controller.reset()
})

test("holdEscape は、開いて送っている間の Esc だけを止める", () => {
  reset()
  const { controller, frame, element } = build()
  const held = (key) => {
    const event = preventable({ key })
    controller.holdEscape(event)
    return event.defaultPrevented
  }

  controller.open({ target: frame })
  assert.equal(held("Escape"), false)

  controller.submitStarted()
  assert.equal(held("Escape"), true)
  assert.equal(held("Enter"), false)

  element.close()
  assert.equal(held("Escape"), false)
})

test("warnBeforeUnload は、開いていて変えているときだけ止める", () => {
  reset()
  const { controller, frame, element } = build()
  controller.remember(rendered(controller.frameTarget))
  frame.form.values = "変えた値"

  // 閉じているときは止めない
  const closed = preventable({ returnValue: undefined })
  controller.warnBeforeUnload(closed)
  assert.equal(closed.defaultPrevented, false)

  element.open = true
  const dirty = preventable({ returnValue: undefined })
  controller.warnBeforeUnload(dirty)
  assert.equal(dirty.defaultPrevented, true)
  assert.equal(dirty.returnValue, "")

  // 変えていなければ止めない
  frame.form.values = "開いたとき"
  const clean = preventable({ returnValue: undefined })
  controller.warnBeforeUnload(clean)
  assert.equal(clean.defaultPrevented, false)
})

test("keepWhileOpen は、対象がダイアログ自身で開いているときだけ止める（morph で入力中のダイアログを閉じさせない）", () => {
  reset()
  const { controller, element } = build()

  const closed = preventable({ target: element })
  controller.keepWhileOpen(closed)
  assert.equal(closed.defaultPrevented, false)

  element.open = true
  const self = preventable({ target: element })
  controller.keepWhileOpen(self)
  assert.equal(self.defaultPrevented, true)

  const child = preventable({ target: { id: "子要素" } })
  controller.keepWhileOpen(child)
  assert.equal(child.defaultPrevented, false)
})

test("leaveOnRedirect と leaveOnMissing は、閉じたあとに届いた応答を捨てる（preventDefault だけで visit しない）", async () => {
  reset()
  const { controller, element } = build()
  element.open = false

  const redirected = preventable({
    detail: { fetchResponse: { redirected: true, location: "/admin", statusCode: 200, responseHTML: Promise.resolve("<html></html>") } }
  })
  controller.leaveOnRedirect(redirected)
  const visited = []
  const missing = preventable({ detail: { response: "応答", visit: (response) => visited.push(response) } })
  controller.leaveOnMissing(missing)
  await new Promise((resolve) => setImmediate(resolve))

  assert.equal(redirected.defaultPrevented, true)
  assert.equal(missing.defaultPrevented, true)
  assert.deepEqual(calls.visit, [])
  assert.deepEqual(visited, [])
})
