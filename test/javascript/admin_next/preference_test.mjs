import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import { test } from "node:test"

// node は拡張子なしの import を解決できないので、ほかのテストと同じく、ソースの import を書き換えて読み込む
const read = (path) => readFile(new URL(`../../../app/javascript/admin_next/${path}`, import.meta.url), "utf8")
const toUrl = (source) => `data:text/javascript;base64,${Buffer.from(source).toString("base64")}`

const libUrl = toUrl(await read("lib/preference.js"))
const { preferenceCookie } = await import(libUrl)
const controllerSource = (await read("controllers/preference_controller.js"))
  .replace(/^import \{ Controller \} from "@hotwired\/stimulus"\n/, "class Controller {}\n")
  .replace("../lib/preference", libUrl)
const { default: PreferenceController } = await import(toUrl(controllerSource))

const element = (choice) => {
  const classes = new Set()
  return {
    attributes: {},
    classes,
    dataset: { preferenceChoiceParam: choice },
    setAttribute(name, value) { this.attributes[name] = String(value) },
    classList: { toggle: (name, on) => (on ? classes.add(name) : classes.delete(name)) }
  }
}

test("cookie はどの画面でも同じ 1 つになるよう path=/ を付け、1 年残す", () => {
  assert.equal(preferenceCookie("touhou_karaoke_admin_page_width", "full"), "touhou_karaoke_admin_page_width=full; path=/; max-age=31536000; samesite=lax")
})

test("選ぶと cookie に残し、対象の属性と、ボタンの押下状態を切り替える", () => {
  const main = element()
  const originalDocument = globalThis.document
  globalThis.document = { cookie: "", querySelector: (selector) => (selector === "#admin-main" ? main : null) }
  const controller = Object.assign(new PreferenceController(), {
    buttonTargets: [element("center"), element("full")],
    cookieValue: "width", choiceValue: "center", selectorValue: "#admin-main", attributeValue: "data-page-width"
  })

  try {
    controller.choose({ params: { choice: "full" } })
    // 値が変わると Stimulus が呼ぶ
    controller.choiceValueChanged(controller.choiceValue)
    assert.match(document.cookie, /^width=full; /)
  } finally {
    globalThis.document = originalDocument
  }

  assert.equal(main.attributes["data-page-width"], "full")
  const [center, full] = controller.buttonTargets
  assert.deepEqual([center.attributes["aria-pressed"], [...center.classes]], ["false", ["btn-plain"]])
  assert.deepEqual([full.attributes["aria-pressed"], [...full.classes]], ["true", ["btn-neutral"]])
})
