import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import { test } from "node:test"

// node は拡張子なしの import を解決できないので、ほかのテストと同じく、ソースの import を書き換えて読み込む
const confirmUrl = new URL("../../../app/javascript/admin_next/lib/confirm.js", import.meta.url).href
const source = await readFile(new URL("../../../app/javascript/admin_next/bulk_edit/leave_guard.js", import.meta.url), "utf8")
const { LeaveGuard, leavesPage, LEAVE_MESSAGE } = await import(
  `data:text/javascript;base64,${Buffer.from(source.replace('from "../lib/confirm"', `from "${confirmUrl}"`)).toString("base64")}`
)

const element = (attributes = {}) => ({
  getAttribute: (name) => attributes[name] ?? null,
  hasAttribute: (name) => name in attributes
})

// 一括編集のフォーム。values を書き換えると「入力が変わった」になる
const build = ({ pending = false, answer = true } = {}) => {
  const form = { values: "開いたとき", ...element(pending ? { "data-admin-bulk-edit-pending": "" } : {}) }
  const asked = []
  const forms = []
  const guard = new LeaveGuard(form, "dialog", {
    confirm: async (dialog, message, confirmForm, submitter) => { asked.push([message, submitter.dataset.adminConfirmLabel]); forms.push(confirmForm); return answer },
    snapshot: (target) => target.values,
    target: new EventTarget()
  })
  return { form, guard, asked, forms }
}

const linkClick = (attributes = { href: "/admin/songs" }, event = {}) => {
  const link = { clicked: 0, click() { this.clicked += 1 }, ...element(attributes) }
  return { link, event: { button: 0, target: { closest: () => link }, defaultPrevented: false, preventDefault() { this.defaultPrevented = true }, ...event } }
}

test("入力が変わっていなければ、リンクも送信もそのまま通す", async () => {
  const { guard, asked } = build()
  const { event } = linkClick()

  await guard.click(event)

  assert.equal(event.defaultPrevented, false)
  assert.deepEqual(asked, [])
})

test("入力が変わっていれば、リンクを止めて確かめ、「移動する」なら押し直す。押し直しでは確かめない", async () => {
  const { form, guard, asked, forms } = build()
  form.values = "原曲を入れた"
  const { link, event } = linkClick()

  await guard.click(event)

  assert.equal(event.defaultPrevented, true)
  assert.deepEqual(asked, [[LEAVE_MESSAGE, "移動する"]])
  assert.deepEqual(forms, [null], "フォームの確認の文言やプレビューの見出しに置き換えない")
  assert.equal(link.clicked, 1)
  assert.equal(guard.dirty, false, "押し直しの移動では、もう確かめない")
})

test("キャンセルすると移らず、次の押下でまた確かめる", async () => {
  const { form, guard, asked } = build({ answer: false })
  form.values = "URL を入れた"
  const { link, event } = linkClick()

  await guard.click(event)
  await guard.click(linkClick().event)

  assert.equal(event.defaultPrevented, true)
  assert.equal(link.clicked, 0)
  assert.equal(asked.length, 2)
  assert.equal(guard.dirty, true)
})

test("チェック結果が反映待ちなら、値が同じでも確かめる", async () => {
  const { guard } = build({ pending: true, answer: false })
  const { event } = linkClick()

  await guard.click(event)

  assert.equal(event.defaultPrevented, true)
})

test("新しいタブ・ダウンロード・ページ内の移動・修飾キーつきの押下は、入力が消えないので止めない", () => {
  const link = (attributes) => element({ href: "/admin/songs", ...attributes })
  const event = (extra = {}) => ({ button: 0, defaultPrevented: false, ...extra })

  assert.equal(leavesPage(link({}), event()), true)
  assert.equal(leavesPage(link({ target: "_self" }), event()), true)
  assert.equal(leavesPage(link({ target: "_blank" }), event()), false)
  assert.equal(leavesPage(link({ download: "" }), event()), false)
  assert.equal(leavesPage(element({ href: "#admin-main" }), event()), false)
  assert.equal(leavesPage(link({}), event({ metaKey: true })), false)
  assert.equal(leavesPage(link({}), event({ button: 1 })), false)
  assert.equal(leavesPage(null, event()), false)
})

test("画面の検索など別のフォームの送信は確かめてから送り直す。自分のフォームと確認ダイアログのフォームは止めない", async () => {
  const { form, guard, asked } = build()
  form.values = "原曲を入れた"
  const search = { submitted: [], requestSubmit(submitter) { this.submitted.push(submitter) }, ...element({ method: "get" }) }
  const searchEvent = { target: search, submitter: "検索", defaultPrevented: false, preventDefault() { this.defaultPrevented = true } }

  await guard.submit({ target: form, preventDefault: () => assert.fail("自分のフォームは止めない") })
  await guard.submit({ target: element({ method: "dialog" }), preventDefault: () => assert.fail("確認ダイアログは止めない") })
  assert.deepEqual(asked, [])

  await guard.submit(searchEvent)
  assert.equal(searchEvent.defaultPrevented, true)
  assert.deepEqual(search.submitted, ["検索"])
})

test("自分のフォームが実際に送られるとき（チェック・反映）は、ページを離れる確認を出さない", () => {
  const { form, guard } = build()
  guard.start()
  form.values = "原曲を入れた"

  const unload = new Event("beforeunload", { cancelable: true })
  guard.target.dispatchEvent(unload)
  assert.equal(unload.defaultPrevented, true, "入力が変わっていれば、ページを離れる前にブラウザが確かめる")

  // 反映の確認でキャンセルされた送信（defaultPrevented）では、まだ離れない
  const cancelled = new Event("submit", { cancelable: true })
  Object.defineProperty(cancelled, "target", { value: form })
  cancelled.preventDefault()
  guard.target.dispatchEvent(cancelled)
  assert.equal(guard.dirty, true)

  const sent = new Event("submit", { cancelable: true })
  Object.defineProperty(sent, "target", { value: form })
  guard.target.dispatchEvent(sent)
  assert.equal(guard.dirty, false)
  guard.stop()
})
