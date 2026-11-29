import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import { mock, test } from "node:test"

// node は拡張子なしの import を解決できないので、ほかのテストと同じく、ソースの import を書き換えて読み込む。
// Stimulus の Controller は代役にする（ここで確かめるのは、通知を出す・消す・読み上げる判断だけ）
const read = (path) => readFile(new URL(`../../../app/javascript/admin_next/${path}`, import.meta.url), "utf8")
const toUrl = (source) => `data:text/javascript;base64,${Buffer.from(source).toString("base64")}`

const controllerSource = (await read("controllers/toasts_controller.js"))
  .replace(/^import \{ Controller \} from "@hotwired\/stimulus"\n/, "class Controller {}\n")
const { default: ToastsController, TOAST_DURATION } = await import(toUrl(controllerSource))

const originalDocument = globalThis.document
const originalRaf = globalThis.requestAnimationFrame
const hadHTMLElement = Object.hasOwn(globalThis, "HTMLElement")
const originalHTMLElement = globalThis.HTMLElement

// document の代役。テストごとに reset で作り直す
let frames
const resetGlobals = ({ popover = true, ariaNotify = false } = {}) => {
  frames = []
  globalThis.requestAnimationFrame = (callback) => { frames.push(callback) }
  globalThis.document = { modals: [], activeElement: null, querySelector(selector) { return selector === "dialog:modal" ? (this.modals[0] ?? null) : null } }
  if (ariaNotify) globalThis.document.ariaNotify = (message) => ariaNotify.push(message)
  // popover が使えるブラウザは HTMLElement.prototype が popover を持つ
  globalThis.HTMLElement = popover ? class { get popover() { return null } } : class {}
}

test.afterEach(() => {
  mock.timers.reset()
})

test.after(() => {
  globalThis.document = originalDocument
  globalThis.requestAnimationFrame = originalRaf
  if (hadHTMLElement) globalThis.HTMLElement = originalHTMLElement
  else delete globalThis.HTMLElement
})

// Stimulus の仕組みは使わず、メソッドだけを取り出して動かす。itemTargets は共有の配列を返し、remove() で外れる
const build = ({ items = 0 } = {}) => {
  const controller = Object.create(ToastsController.prototype)
  const list = []
  const region = {
    hidden: false,
    open: false,
    hover: false,
    inside: new Set(),
    calls: { show: 0, hide: 0, matches: [] },
    matches(selector) {
      this.calls.matches.push(selector)
      if (selector === ":hover") return this.hover
      if (selector === ":popover-open") {
        if (this.noPopover) throw new Error("popover を知らないブラウザでは :popover-open は例外")
        return this.open
      }
      return false
    },
    contains(node) { return node != null && this.inside.has(node) },
    showPopover() { this.calls.show += 1; this.open = true },
    hidePopover() { this.calls.hide += 1; this.open = false }
  }
  const announcer = { textContent: "" }
  const announcerLabel = { hidden: true }
  const element = { id: "toast-root" }
  Object.defineProperty(controller, "element", { value: element })
  Object.defineProperty(controller, "regionTarget", { value: region })
  Object.defineProperty(controller, "itemTargets", { get: () => list })
  Object.defineProperty(controller, "announcerTarget", { value: announcer })
  Object.defineProperty(controller, "announcerLabelTarget", { value: announcerLabel })

  const addItem = ({ message = "保存しました", connected = true } = {}) => {
    const item = {
      isConnected: connected,
      toastTimer: undefined,
      removed: 0,
      focusInside: false,
      messageNode: message === null ? null : { textContent: message },
      remove() {
        this.removed += 1
        this.isConnected = false
        const index = list.indexOf(this)
        if (index >= 0) list.splice(index, 1)
      },
      // 閉じるボタンの名前が textContent に混ざる想定の親（読み上げ対象は [data-toasts-message] だけ）
      querySelector(selector) { return selector === "[data-toasts-message]" ? this.messageNode : null },
      contains(node) { return node != null && (node === this || node === this.focusNode) }
    }
    list.push(item)
    return item
  }
  for (let i = 0; i < items; i += 1) addItem()
  return { controller, region, announcer, announcerLabel, element, list, addItem }
}

test("popover が使えるとき、show は showPopover を 1 回だけ呼び、開いている置き場にもう一度は呼ばない（例外になる）", () => {
  resetGlobals()
  const { controller, region, addItem } = build()
  const item = addItem()

  controller.show(item)
  assert.equal(region.calls.show, 1)
  assert.equal(region.open, true)

  controller.show(item)
  assert.equal(region.calls.show, 1)
})

test("popover が使えるとき、closeRegion は開いているときだけ hidePopover を呼ぶ（閉じた置き場に呼ぶと不要な処理になる）", () => {
  resetGlobals()
  const { controller, region } = build()

  controller.closeRegion()
  assert.equal(region.calls.hide, 0)

  region.open = true
  controller.closeRegion()
  assert.equal(region.calls.hide, 1)
  assert.equal(region.open, false)
})

test("popover が使えるとき、connect は置き場を hidden にしない", () => {
  resetGlobals()
  const { controller, region } = build()

  controller.connect()
  assert.equal(region.hidden, false)
})

test("popover が使えないブラウザ（HTMLElement に popover がない）では、connect が置き場を hidden にする", () => {
  resetGlobals({ popover: false })
  const { controller, region } = build()

  controller.connect()
  assert.equal(region.hidden, true)
})

test("HTMLElement 自体がない環境でも、popover なしとして扱い、connect が置き場を hidden にする", () => {
  resetGlobals()
  delete globalThis.HTMLElement
  const { controller, region } = build()

  controller.connect()
  assert.equal(region.hidden, true)
})

test("popover が使えないとき、show は hidden を外し、閉じると hidden に戻す。:popover-open は一度も見ない（見ると例外になる）", () => {
  resetGlobals({ popover: false })
  const { controller, region, addItem } = build()
  region.noPopover = true
  region.hidden = true
  const item = addItem()

  controller.show(item)
  assert.equal(region.hidden, false)
  assert.equal(region.calls.show, 0)

  controller.closeRegion()
  assert.equal(region.hidden, true)
  assert.equal(region.calls.hide, 0)
  assert.equal(region.calls.matches.includes(":popover-open"), false)
})

test("itemTargetConnected は、ほかの通知を消して、新しい 1 件だけにする（積むと、どれが今の結果か分からない）", () => {
  resetGlobals()
  const { controller, list, addItem } = build()
  const first = addItem()
  const second = addItem()
  const current = addItem()

  controller.itemTargetConnected(current)

  assert.equal(first.removed, 1)
  assert.equal(second.removed, 1)
  assert.equal(current.removed, 0)
  assert.deepEqual(list, [current])
})

test("itemTargetConnected は、モーダルが開いている間は出さず、その close を待ち、閉じたら出す", () => {
  resetGlobals()
  const { controller, region, addItem } = build()
  const item = addItem()
  const listeners = []
  const modal = { addEventListener: (type, handler, options) => listeners.push({ type, handler, options }) }
  document.modals = [modal]

  controller.itemTargetConnected(item)
  assert.equal(region.calls.show, 0)
  assert.equal(listeners.length, 1)
  assert.equal(listeners[0].type, "close")
  assert.deepEqual(listeners[0].options, { once: true })

  document.modals = []
  listeners[0].handler()
  assert.equal(region.calls.show, 1)
})

test("itemTargetConnected は、閉じたあとに別のモーダルが残っている（重なった確認ダイアログ）なら、もう一度待つ。残っていなければ出す", () => {
  resetGlobals()
  const { controller, region, addItem } = build()
  const item = addItem()
  const firstListeners = []
  const secondListeners = []
  const first = { addEventListener: (type, handler) => firstListeners.push({ type, handler }) }
  const second = { addEventListener: (type, handler) => secondListeners.push({ type, handler }) }
  document.modals = [first]

  controller.itemTargetConnected(item)

  // 1 つ目が閉じた時点で、2 つ目がまだ開いている
  document.modals = [second]
  firstListeners[0].handler()
  assert.equal(region.calls.show, 0)
  assert.equal(secondListeners.length, 1)
  assert.equal(secondListeners[0].type, "close")

  document.modals = []
  secondListeners[0].handler()
  assert.equal(region.calls.show, 1)
})

test("show は、もう画面から外れた通知（isConnected が false）には何もしない（待っている間に消えたかもしれない）", () => {
  const notified = []
  resetGlobals({ ariaNotify: notified })
  const { controller, region, list, addItem } = build()
  const item = addItem({ connected: false })

  controller.show(item)
  assert.equal(region.calls.show, 0)
  assert.deepEqual(notified, [])
  assert.equal(frames.length, 0)
  assert.equal(item.toastTimer, undefined)
  assert.equal(list.length, 1)
})

test("ariaNotify があるときは、前後の空白を除いた文だけを渡す（閉じるボタンの名前は読まず、live region は触らない）", () => {
  const notified = []
  resetGlobals({ ariaNotify: notified })
  const { controller, announcer, announcerLabel, addItem } = build()
  const item = addItem({ message: "  保存しました\n" })

  controller.show(item)

  assert.deepEqual(notified, ["保存しました"])
  assert.equal(announcer.textContent, "")
  assert.equal(announcerLabel.hidden, true)
  assert.equal(frames.length, 0)
})

test("ariaNotify がないときは、live region をいったん空にして、次のフレームで文を入れ、見出しを出す", () => {
  resetGlobals()
  const { controller, announcer, announcerLabel, addItem } = build()
  announcer.textContent = "前の文"
  const item = addItem({ message: "保存しました" })

  controller.show(item)

  assert.equal(announcer.textContent, "")
  assert.equal(announcerLabel.hidden, false)
  assert.equal(frames.length, 1)

  frames[0]()
  assert.equal(announcer.textContent, "保存しました")
})

test("文が空（空白だけ・文の要素がない）の通知は、何も読み上げない", () => {
  const notified = []
  resetGlobals({ ariaNotify: notified })
  const { controller, announcer, announcerLabel, addItem } = build()

  controller.show(addItem({ message: "   " }))
  controller.show(addItem({ message: null }))
  assert.deepEqual(notified, [])

  // ariaNotify がないブラウザでも、live region と見出しは触らない
  delete document.ariaNotify
  controller.show(addItem({ message: "" }))
  assert.equal(frames.length, 0)
  assert.equal(announcerLabel.hidden, true)
  assert.equal(announcer.textContent, "")
})

test("通知は TOAST_DURATION がたつと消える。それより前には消えない", () => {
  resetGlobals({ ariaNotify: [] })
  mock.timers.enable({ apis: ["setTimeout"] })
  const { controller, list, addItem } = build()
  const item = addItem()

  controller.show(item)
  mock.timers.tick(TOAST_DURATION - 1)
  assert.equal(item.removed, 0)

  mock.timers.tick(1)
  assert.equal(item.removed, 1)
  assert.deepEqual(list, [])
})

test("pause（mouseenter・focusin）の間は消えない。pause は予約済みのタイマーを止める", () => {
  resetGlobals({ ariaNotify: [] })
  mock.timers.enable({ apis: ["setTimeout"] })
  const { controller, region, addItem } = build()
  const item = addItem()
  controller.show(item)

  controller.pause({ type: "mouseenter" })
  mock.timers.tick(TOAST_DURATION * 3)
  assert.equal(item.removed, 0)
  assert.equal(controller.paused, true)

  // フォーカスでも同じ（置き場の外から来た focusin は、戻り先も覚える）
  const outside = { name: "外のボタン" }
  controller.pause({ type: "focusin", relatedTarget: outside })
  mock.timers.tick(TOAST_DURATION * 3)
  assert.equal(item.removed, 0)
  assert.equal(controller.returnFocusTo, outside)
  assert.equal(region.calls.show, 1)
})

test("resume は、止めたあとで本当に再開したとき、消えるまでの時間を最初から数え直す", () => {
  resetGlobals({ ariaNotify: [] })
  mock.timers.enable({ apis: ["setTimeout"] })
  const { controller, addItem } = build()
  const item = addItem()
  controller.show(item)

  mock.timers.tick(TOAST_DURATION - 100)
  controller.pause({ type: "mouseenter" })
  controller.resume({ type: "mouseleave" })
  assert.equal(controller.paused, false)

  mock.timers.tick(TOAST_DURATION - 1)
  assert.equal(item.removed, 0)
  mock.timers.tick(1)
  assert.equal(item.removed, 1)
})

test("resume は、focusout の移り先（relatedTarget）がまだ置き場の中なら、止めたままにする", () => {
  resetGlobals({ ariaNotify: [] })
  mock.timers.enable({ apis: ["setTimeout"] })
  const { controller, region, addItem } = build()
  const item = addItem()
  const closeButton = { name: "閉じる" }
  region.inside.add(closeButton)
  controller.show(item)
  controller.pause({ type: "focusin", relatedTarget: null })

  controller.resume({ type: "focusout", relatedTarget: closeButton })
  assert.equal(controller.paused, true)
  mock.timers.tick(TOAST_DURATION * 3)
  assert.equal(item.removed, 0)

  // 置き場の外（または null）へ出たなら再開する
  controller.resume({ type: "focusout", relatedTarget: null })
  assert.equal(controller.paused, false)
  mock.timers.tick(TOAST_DURATION)
  assert.equal(item.removed, 1)
})

test("resume は、mouseleave でも、フォーカスがまだ置き場の中にあるなら止めたままにする", () => {
  resetGlobals({ ariaNotify: [] })
  mock.timers.enable({ apis: ["setTimeout"] })
  const { controller, region, addItem } = build()
  const item = addItem()
  const focused = { name: "閉じる" }
  region.inside.add(focused)
  controller.show(item)
  controller.pause({ type: "mouseenter" })
  document.activeElement = focused

  controller.resume({ type: "mouseleave" })
  assert.equal(controller.paused, true)
  mock.timers.tick(TOAST_DURATION * 3)
  assert.equal(item.removed, 0)

  document.activeElement = { name: "外" }
  controller.resume({ type: "mouseleave" })
  assert.equal(controller.paused, false)
  mock.timers.tick(TOAST_DURATION)
  assert.equal(item.removed, 1)
})

test("show は paused を決め直す。前の通知から残った paused = true が、新しい通知を消えないままにしない", () => {
  resetGlobals({ ariaNotify: [] })
  mock.timers.enable({ apis: ["setTimeout"] })
  const { controller, region, addItem } = build()
  controller.paused = true
  const item = addItem()

  controller.show(item)
  assert.equal(controller.paused, false)
  mock.timers.tick(TOAST_DURATION)
  assert.equal(item.removed, 1)

  // マウスが乗っている（:hover）・フォーカスが中にあるなら、止めたまま始める
  region.hover = true
  const hovered = addItem()
  controller.show(hovered)
  assert.equal(controller.paused, true)
  mock.timers.tick(TOAST_DURATION * 3)
  assert.equal(hovered.removed, 0)

  region.hover = false
  const focused = { name: "閉じる" }
  region.inside.add(focused)
  document.activeElement = focused
  const focusedItem = addItem()
  controller.show(focusedItem)
  assert.equal(controller.paused, true)
  mock.timers.tick(TOAST_DURATION * 3)
  assert.equal(focusedItem.removed, 0)
})

test("dismiss は、通知を消す", () => {
  resetGlobals()
  const { controller, list, addItem } = build()
  const item = addItem()
  const button = { closest: (selector) => (selector === "[data-toasts-target~='item']" ? item : null) }

  controller.dismiss({ currentTarget: button })
  assert.equal(item.removed, 1)
  assert.deepEqual(list, [])
})

test("dismiss は、通知が見つからない（item の中にない）ボタンなら何もしない", () => {
  resetGlobals()
  const { controller, addItem } = build()
  const item = addItem()

  controller.dismiss({ currentTarget: { closest: () => null } })
  assert.equal(item.removed, 0)
})

test("dismiss は、消した通知にフォーカスがあったら、pause が覚えた置き場に入る前の場所へフォーカスを戻す", () => {
  resetGlobals()
  const { controller, region, addItem } = build()
  const item = addItem()
  const closeButton = { name: "閉じる" }
  item.focusNode = closeButton
  region.inside.add(closeButton)
  const focusCalls = []
  const before = { name: "編集ボタン", focus: () => focusCalls.push("focus") }
  controller.pause({ type: "focusin", relatedTarget: before })
  document.activeElement = closeButton

  controller.dismiss({ currentTarget: { closest: () => item } })
  assert.equal(item.removed, 1)
  assert.deepEqual(focusCalls, ["focus"])
})

test("dismiss は、フォーカスが通知の外にあったなら focus を呼ばない（フォーカスを奪わない）", () => {
  resetGlobals()
  const { controller, addItem } = build()
  const item = addItem()
  const focusCalls = []
  controller.returnFocusTo = { focus: () => focusCalls.push("focus") }
  document.activeElement = { name: "別の入力欄" }

  controller.dismiss({ currentTarget: { closest: () => item } })
  assert.equal(item.removed, 1)
  assert.deepEqual(focusCalls, [])
})

test("pause は、置き場の中どうしの focusin では戻り先を上書きしない（中で移っただけ）", () => {
  resetGlobals()
  const { controller, region } = build()
  const before = { name: "編集ボタン" }
  const inner = { name: "閉じる" }
  region.inside.add(inner)

  controller.pause({ type: "focusin", relatedTarget: before })
  controller.pause({ type: "focusin", relatedTarget: inner })
  assert.equal(controller.returnFocusTo, before)

  // mouseenter では戻り先を触らない
  controller.pause({ type: "mouseenter" })
  assert.equal(controller.returnFocusTo, before)
})

test("dismiss は、戻り先がない（外の窓から入ったなど）ときも、例外にならない", () => {
  resetGlobals()
  const { controller, region, addItem } = build()
  const item = addItem()
  const closeButton = { name: "閉じる" }
  item.focusNode = closeButton
  region.inside.add(closeButton)
  controller.pause({ type: "focusin", relatedTarget: null })
  document.activeElement = closeButton

  assert.doesNotThrow(() => controller.dismiss({ currentTarget: { closest: () => item } }))
  assert.equal(item.removed, 1)
})

test("itemTargetDisconnected は、通知が 1 件も残っていないときだけ置き場を閉じる", () => {
  resetGlobals()
  const { controller, region, list, addItem } = build()
  region.open = true
  const first = addItem()
  const second = addItem()

  first.remove()
  controller.itemTargetDisconnected()
  assert.equal(region.calls.hide, 0)
  assert.equal(region.open, true)

  second.remove()
  assert.equal(list.length, 0)
  controller.itemTargetDisconnected()
  assert.equal(region.calls.hide, 1)
  assert.equal(region.open, false)
})

test("keep は、読み直しの対象が置き場そのもの（event.target が element）のときだけ preventDefault する", () => {
  resetGlobals()
  const { controller, element } = build()
  const eventFor = (target) => ({ target, prevented: 0, preventDefault() { this.prevented += 1 } })

  const own = eventFor(element)
  controller.keep(own)
  assert.equal(own.prevented, 1)

  const other = eventFor({ id: "ほかの要素" })
  controller.keep(other)
  assert.equal(other.prevented, 0)
})
