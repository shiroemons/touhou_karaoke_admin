import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import { test } from "node:test"

// node は拡張子なしの import を解決できないので、ほかのテストと同じく、ソースの import を書き換えて読み込む。
// Stimulus の Controller と IntersectionObserver は代役にする
const source = (await readFile(new URL("../../../app/javascript/admin_next/controllers/players_controller.js", import.meta.url), "utf8"))
  .replace(/^import \{ Controller \} from "@hotwired\/stimulus"\n/, "class Controller {}\n")
const { default: PlayersController } = await import(`data:text/javascript;base64,${Buffer.from(source).toString("base64")}`)

const originalObserver = globalThis.IntersectionObserver
globalThis.IntersectionObserver = class {
  constructor(callback, options) {
    this.callback = callback
    this.options = options
    this.observed = new Set()
  }
  observe(element) { this.observed.add(element) }
  unobserve(element) { this.observed.delete(element) }
}
test.after(() => { globalThis.IntersectionObserver = originalObserver })

const buildPlayer = (attributes = {}) => {
  const player = {
    attributes: new Map(Object.entries(attributes)),
    writes: 0,
    dataset: { playerSrc: "https://www.youtube-nocookie.com/embed/abcdefghijk" },
    hasAttribute: (name) => player.attributes.has(name),
    setAttribute: (name, value) => { player.writes += 1; player.attributes.set(name, value) }
  }
  return player
}

const build = (...players) => {
  const controller = Object.create(PlayersController.prototype)
  Object.defineProperty(controller, "playerTargets", { value: players })
  controller.initialize()
  players.forEach((player) => controller.playerTargetConnected(player))
  const show = (target, intersectionRatio) => controller.observer.callback([{ target, intersectionRatio }])
  return { controller, show }
}

test("見えたプレーヤーだけを、1 回だけ読み込む", () => {
  const [first, second] = [buildPlayer(), buildPlayer()]
  const { controller, show } = build(first, second)

  show(first, 0)
  show(first, 0.2)
  assert.equal(first.hasAttribute("src"), false)

  show(first, 0.25)
  show(first, 1)
  assert.equal(first.attributes.get("src"), first.dataset.playerSrc)
  assert.equal(first.writes, 1)
  assert.equal(second.hasAttribute("src"), false)
  assert.deepEqual([...controller.observer.observed], [second])
})

test("画面の少し先のものは読み込まない", () => {
  const { controller } = build()

  assert.equal(controller.observer.options.rootMargin, undefined)
  assert.equal(controller.observer.options.threshold, 0.25)
})

test("読み込み済みのプレーヤーは見張り直さず、消えたプレーヤーは見張りをやめる", () => {
  const [loaded, removed] = [buildPlayer({ src: "https://example.com" }), buildPlayer()]
  const { controller } = build(loaded, removed)

  controller.playerTargetDisconnected(removed)

  assert.equal(controller.observer.observed.size, 0)
})

test("保存のあとの読み直しで消えそうになる src だけを残す", () => {
  const player = buildPlayer({ src: "https://example.com" })
  const { controller } = build(player)
  const kept = (target, attributeName, mutationType) => {
    let prevented = false
    controller.keepSource({ target, detail: { attributeName, mutationType }, preventDefault: () => { prevented = true } })
    return prevented
  }

  assert.equal(kept(player, "src", "remove"), true)
  assert.equal(kept(player, "src", "update"), false)
  assert.equal(kept(player, "title", "remove"), false)
  assert.equal(kept(buildPlayer(), "src", "remove"), false)
})
