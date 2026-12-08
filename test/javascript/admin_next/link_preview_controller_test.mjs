import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import { mock, test } from "node:test"

// node は拡張子なしの import を解決できないので、ほかのテストと同じく、ソースの import を書き換えて読み込む。
// Stimulus の Controller は代役にする（ここで確かめるのは、開く・閉じる・残す判断だけ）
const source = (await readFile(new URL("../../../app/javascript/admin_next/controllers/link_preview_controller.js", import.meta.url), "utf8"))
  .replace(/^import \{ Controller \} from "@hotwired\/stimulus"\n/, "class Controller {}\n")
const { default: LinkPreviewController, OPEN_DELAY, SWITCH_DELAY, CLOSE_DELAY, CLOSE_DELAY_APART, WINDOW_FEATURES } =
  await import(`data:text/javascript;base64,${Buffer.from(source).toString("base64")}`)

const originalDocument = globalThis.document
const originalCSS = globalThis.CSS

test.beforeEach(() => {
  mock.timers.enable({ apis: ["setTimeout"] })
  globalThis.document = { activeElement: null, importNode: (content) => `複製した${content}` }
  globalThis.CSS = { supports: () => true }
})

test.afterEach(() => mock.timers.reset())

test.after(() => {
  globalThis.document = originalDocument
  globalThis.CSS = originalCSS
})

const buildLink = (label) => {
  const styles = new Map()
  const link = {
    isConnected: true,
    focusVisible: false,
    focusCount: 0,
    styles,
    style: { setProperty: (name, value) => styles.set(name, value), removeProperty: (name) => styles.delete(name) },
    matches: (selector) => selector === ":focus-visible" && link.focusVisible,
    focus: () => { link.focusCount += 1 },
    closest: () => host
  }
  const host = { dataset: { linkPreview: label }, querySelector: (selector) => (selector === "a" ? link : { content: `${label}の中身` }) }
  return link
}

const elsewhere = { closest: () => null, matches: () => false }

const build = () => {
  const controller = Object.create(LinkPreviewController.prototype)
  const iframe = { inPanel: true, matches: () => false }
  const content = { children: [], contains: (node) => node === iframe, replaceChildren(...nodes) { this.children = nodes } }
  const element = {
    open: false,
    contains: (node) => Boolean(node?.inPanel),
    matches: () => element.open,
    showPopover: () => { element.open = true },
    hidePopover: () => { element.open = false }
  }
  const label = { textContent: "" }
  Object.defineProperty(controller, "element", { value: element })
  Object.defineProperty(controller, "contentTarget", { value: content })
  Object.defineProperty(controller, "labelTarget", { value: label })

  const hover = (target, pointerType = "mouse") => controller.hover({ target, pointerType })
  return { controller, content, element, hover, iframe, label }
}

const openWith = (preview, link) => {
  preview.hover(link)
  mock.timers.tick(OPEN_DELAY)
}

test("リンクに乗せ続けると開き、サーバーの用意した中身を複製して出す", () => {
  const preview = build()
  const link = buildLink("YouTube")

  preview.hover(link)
  mock.timers.tick(OPEN_DELAY - 1)
  assert.equal(preview.element.open, false)

  mock.timers.tick(1)
  assert.equal(preview.element.open, true)
  assert.equal(preview.label.textContent, "YouTube")
  assert.deepEqual(preview.content.children, ["複製したYouTubeの中身"])
  assert.equal(link.styles.get("anchor-name"), "--admin-link-preview")
})

test("通り過ぎただけでは開かない", () => {
  const preview = build()

  preview.hover(buildLink("YouTube"))
  mock.timers.tick(OPEN_DELAY - 1)
  preview.hover(elsewhere)
  mock.timers.tick(OPEN_DELAY * 2)

  assert.equal(preview.element.open, false)
})

test("タッチとペンでは開かない", () => {
  const preview = build()

  preview.hover(buildLink("YouTube"), "touch")
  preview.hover(buildLink("YouTube"), "pen")
  mock.timers.tick(OPEN_DELAY * 2)

  assert.equal(preview.element.open, false)
})

test("プレビューへ移っても閉じず、両方から離れると閉じて中身を捨てる", () => {
  const preview = build()
  const link = buildLink("YouTube")
  openWith(preview, link)

  preview.hover(elsewhere)
  mock.timers.tick(CLOSE_DELAY - 1)
  preview.hover({ inPanel: true })
  mock.timers.tick(CLOSE_DELAY * 5)
  assert.equal(preview.element.open, true)

  preview.hover(elsewhere)
  mock.timers.tick(CLOSE_DELAY)
  assert.equal(preview.element.open, false)
  assert.deepEqual(preview.content.children, [])
  assert.equal(link.styles.has("anchor-name"), false)
})

test("ページの外へ出たときも閉じる", () => {
  const preview = build()
  openWith(preview, buildLink("YouTube"))

  preview.controller.leaveWindow({ pointerType: "mouse", relatedTarget: elsewhere })
  mock.timers.tick(CLOSE_DELAY * 5)
  assert.equal(preview.element.open, true)

  preview.controller.leaveWindow({ pointerType: "mouse", relatedTarget: null })
  mock.timers.tick(CLOSE_DELAY)
  assert.equal(preview.element.open, false)
})

test("位置を合わせられないブラウザでは、離れたプレビューへ移る時間を長めに待つ", () => {
  globalThis.CSS = { supports: () => false }
  const preview = build()
  openWith(preview, buildLink("YouTube"))

  preview.hover(elsewhere)
  mock.timers.tick(CLOSE_DELAY_APART - 1)
  assert.equal(preview.element.open, true)

  mock.timers.tick(1)
  assert.equal(preview.element.open, false)
})

test("開いているときは、別のリンクへ短い間で切り替わる。途中でプレビューに入ったら切り替えない", () => {
  const preview = build()
  const first = buildLink("YouTube")
  openWith(preview, first)

  preview.hover(buildLink("Spotify"))
  mock.timers.tick(SWITCH_DELAY - 1)
  preview.hover({ inPanel: true })
  mock.timers.tick(OPEN_DELAY * 2)
  assert.equal(preview.label.textContent, "YouTube")

  preview.hover(buildLink("Spotify"))
  mock.timers.tick(SWITCH_DELAY)
  assert.equal(preview.label.textContent, "Spotify")
  assert.deepEqual(preview.content.children, ["複製したSpotifyの中身"])
  assert.equal(first.styles.has("anchor-name"), false)
})

test("プレーヤーを操作したら、離れても、別のリンクに乗せても残す。外を押すと閉じる", () => {
  const preview = build()
  openWith(preview, buildLink("YouTube"))

  globalThis.document.activeElement = preview.iframe
  preview.hover(elsewhere)
  mock.timers.tick(CLOSE_DELAY * 5)
  preview.hover(buildLink("Spotify"))
  mock.timers.tick(OPEN_DELAY * 2)
  assert.equal(preview.element.open, true)
  assert.equal(preview.label.textContent, "YouTube")

  preview.controller.press({ target: { inPanel: true } })
  assert.equal(preview.element.open, true)

  preview.controller.press({ target: elsewhere })
  assert.equal(preview.element.open, false)
  assert.deepEqual(preview.content.children, [])
})

test("Esc で閉じたら、同じリンクにいる間は開き直さない。離れて戻れば開く", () => {
  const preview = build()
  const link = buildLink("YouTube")
  openWith(preview, link)

  preview.controller.dismiss()
  assert.equal(preview.element.open, false)
  openWith(preview, link)
  assert.equal(preview.element.open, false)

  preview.hover(elsewhere)
  openWith(preview, link)
  assert.equal(preview.element.open, true)
})

test("開くのを待っている間の Esc でも、開かない", () => {
  const preview = build()

  preview.hover(buildLink("YouTube"))
  preview.controller.dismiss()
  mock.timers.tick(OPEN_DELAY * 2)

  assert.equal(preview.element.open, false)
})

test("閉じるボタンや中のプレーヤーにフォーカスがあったら、リンクへ戻す", () => {
  const preview = build()
  const link = buildLink("YouTube")
  openWith(preview, link)
  globalThis.document.activeElement = preview.iframe

  preview.controller.dismiss()

  assert.equal(link.focusCount, 1)
})

test("リンクを押したら、待っている間でも開いているときでも出さない", () => {
  const preview = build()
  const link = buildLink("YouTube")

  preview.hover(link)
  preview.controller.press({ target: link })
  mock.timers.tick(OPEN_DELAY * 2)
  assert.equal(preview.element.open, false)
})

// ブラウザは、押したあとに同じリンクへ focusin を送る。そのあとリンクの中で動いても、離れるまでは出さない
test("リンクを押してフォーカスが移ったあと、同じリンクの中で動いても出さない", () => {
  const preview = build()
  const link = buildLink("YouTube")

  preview.hover(link)
  preview.controller.press({ target: link })
  preview.controller.focus({ target: link })
  openWith(preview, link)
  assert.equal(preview.element.open, false)

  preview.hover(elsewhere)
  openWith(preview, link)
  assert.equal(preview.element.open, true)
})

test("キーボードで開いて Esc で閉じたら、マウスが別のリンクを通っても開き直さない", () => {
  const preview = build()
  const [link, other] = [buildLink("YouTube"), buildLink("Spotify")]
  link.focusVisible = true
  preview.controller.focus({ target: link })
  mock.timers.tick(OPEN_DELAY)
  preview.controller.dismiss()

  preview.hover(other)
  preview.hover(elsewhere)
  mock.timers.tick(OPEN_DELAY * 2)
  assert.equal(preview.element.open, false)

  // 別のリンクのプレビューは開き、離れると閉じる
  openWith(preview, other)
  assert.equal(preview.label.textContent, "Spotify")
  preview.hover(elsewhere)
  mock.timers.tick(CLOSE_DELAY)
  assert.equal(preview.element.open, false)

  preview.controller.blur()
  preview.controller.focus({ target: link })
  mock.timers.tick(OPEN_DELAY)
  assert.equal(preview.label.textContent, "YouTube")
  assert.equal(preview.element.open, true)
})

test("別のページへ移るときは、閉じて、いた所も忘れる", () => {
  const preview = build()
  const link = buildLink("YouTube")
  openWith(preview, link)

  preview.controller.reset()
  assert.equal(preview.element.open, false)
  preview.controller.blur()
  mock.timers.tick(OPEN_DELAY * 2)
  assert.equal(preview.element.open, false)
})

test("キーボードで移ると開き、離れると閉じる。押して付いたフォーカスでは開かない", () => {
  const preview = build()
  const link = buildLink("YouTube")

  preview.controller.focus({ target: link })
  mock.timers.tick(OPEN_DELAY)
  assert.equal(preview.element.open, false)

  link.focusVisible = true
  preview.controller.focus({ target: link })
  mock.timers.tick(OPEN_DELAY)
  assert.equal(preview.element.open, true)

  preview.controller.blur()
  mock.timers.tick(CLOSE_DELAY)
  assert.equal(preview.element.open, false)
})

test("キーボードで開いたまま、マウスが空白を通っても残す。別のリンクに乗せたら切り替え、離れても戻らない", () => {
  const preview = build()
  const link = buildLink("YouTube")
  link.focusVisible = true
  preview.controller.focus({ target: link })
  mock.timers.tick(OPEN_DELAY)

  preview.hover(elsewhere)
  mock.timers.tick(CLOSE_DELAY * 5)
  assert.equal(preview.label.textContent, "YouTube")
  assert.equal(preview.element.open, true)

  preview.hover(buildLink("Spotify"))
  mock.timers.tick(SWITCH_DELAY)
  assert.equal(preview.label.textContent, "Spotify")

  preview.hover(elsewhere)
  mock.timers.tick(OPEN_DELAY * 2)
  assert.equal(preview.element.open, false)
})

test("待っている間にリンクが消えたら開かない。popover のないブラウザでも開かない", () => {
  const preview = build()
  const link = buildLink("YouTube")
  preview.hover(link)
  link.isConnected = false
  mock.timers.tick(OPEN_DELAY)
  assert.deepEqual(preview.content.children, [])

  const old = build()
  old.element.showPopover = undefined
  openWith(old, buildLink("YouTube"))
  assert.deepEqual(old.content.children, [])
})

test("別の窓で開いたら閉じて、戻ってきても同じリンクでは開き直さない", (t) => {
  const opened = []
  globalThis.window = { open: (...args) => { opened.push(args) } }
  t.after(() => { delete globalThis.window })
  const preview = build()
  const link = buildLink("JOYSOUND")
  openWith(preview, link)

  preview.controller.openWindow({ params: { url: "https://www.joysound.com/web/search/song/1" } })
  assert.deepEqual(opened, [["https://www.joysound.com/web/search/song/1", "_blank", WINDOW_FEATURES]])
  assert.match(WINDOW_FEATURES, /\bnoopener\b/)
  assert.equal(preview.element.open, false)

  openWith(preview, link)
  assert.equal(preview.element.open, false)
})

test("ページを読み終わったら、「読み込み中…」を隠す印を付ける", () => {
  const iframe = { dataset: {} }

  build().controller.loaded({ target: iframe })

  assert.deepEqual(iframe.dataset, { loaded: "" })
})

test("読み込みに失敗しても、ページを応答の画面へ移さない", () => {
  const preview = build()
  const frame = { textContent: "" }
  let prevented = false

  preview.controller.fail({ target: frame, preventDefault: () => { prevented = true } })

  assert.equal(prevented, true)
  assert.equal(frame.textContent, "読み込めませんでした")
})
