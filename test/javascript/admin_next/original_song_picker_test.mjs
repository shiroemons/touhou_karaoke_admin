import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import { test } from "node:test"

class FakeClassList {
  add() {}
}

class FakeElement {
  constructor({ dataset = {}, hidden = false, rect = {}, textContent = "", value = "" } = {}) {
    this.attributes = {}
    this.children = []
    this.classList = new FakeClassList()
    this.dataset = dataset
    this.eventListeners = {}
    this.isConnected = true
    this.hidden = hidden
    this.parent = undefined
    this.rect = { bottom: 40, left: 8, top: 10, width: 180, ...rect }
    this.style = {}
    this.textContent = textContent
    this.title = ""
    this.type = undefined
    this.value = value
  }

  addEventListener(type, callback) {
    this.eventListeners[type] ||= []
    this.eventListeners[type].push(callback)
  }

  appendChild(child) {
    child.parent = this
    this.children.push(child)
  }

  closest(selector) {
    return matchesSelector(this, selector) ? this : this.parent?.closest(selector)
  }

  dispatch(type, event = {}) {
    return Promise.all((this.eventListeners[type] || []).map((callback) => callback({ target: this, ...event })))
  }

  dispatchEvent(event) {
    this.dispatchedEvents ||= []
    this.dispatchedEvents.push(event.type)
  }

  focus(options) {
    this.focused = true
    this.focusOptions = options
  }

  getBoundingClientRect() {
    return this.rect
  }

  querySelector(selector) {
    return this.querySelectorAll(selector)[0]
  }

  querySelectorAll(selector) {
    return collectDescendants(this).filter((element) => matchesSelector(element, selector))
  }

  set innerHTML(value) {
    this.children = []
    this._innerHTML = value
  }

  get innerHTML() {
    return this._innerHTML || ""
  }

  setAttribute(name, value) {
    this.attributes[name] = value.toString()
  }
}

const collectDescendants = (element) =>
  element.children.flatMap((child) => [child, ...collectDescendants(child)])

const matchesSelector = (element, selector) => {
  const dataSelector = selector.match(/^\[data-([a-z0-9-]+)\]$/)
  if (dataSelector) return dataSelectorToProperty(dataSelector[1]) in element.dataset

  const attributeSelector = selector.match(/^meta\[name='csrf-token'\]$/)
  if (attributeSelector) return element.tagName === "META" && element.name === "csrf-token"

  return false
}

const dataSelectorToProperty = (name) =>
  name.replace(/-([a-z0-9])/g, (_, character) => character.toUpperCase())

const buildPicker = ({ initialValue = "" } = {}) => {
  const picker = new FakeElement({
    dataset: {
      adminOriginalSongPicker: "true",
      optionsUrl: "/options",
      resolveUrl: "/resolve",
    },
  })
  const valueInput = new FakeElement({ dataset: { adminOriginalSongValue: "true" }, value: initialValue })
  const chips = new FakeElement({ dataset: { adminOriginalSongChips: "true" } })
  const search = new FakeElement({ dataset: { adminOriginalSongSearch: "true" } })
  const status = new FakeElement({ dataset: { adminOriginalSongPickerStatus: "true" } })
  const options = new FakeElement({ dataset: { adminOriginalSongOptions: "true" }, hidden: true })
  options.id = "admin-original-song-options-test"

  ;[valueInput, chips, search, status, options].forEach((child) => picker.appendChild(child))

  return { chips, options, picker, search, status, valueInput }
}

const originalDocument = globalThis.document
const originalFetch = globalThis.fetch
const originalWindow = globalThis.window
const documentEventListeners = {}
const createdElements = []

globalThis.document = {
  addEventListener: (type, callback) => {
    documentEventListeners[type] ||= []
    documentEventListeners[type].push(callback)
  },
  createElement: () => {
    const element = new FakeElement()
    createdElements.push(element)
    return element
  },
  querySelector: () => ({ content: "csrf-token" }),
  querySelectorAll: () => [],
}
globalThis.window = {
  addEventListener: (type, callback) => {
    documentEventListeners[`window:${type}`] ||= []
    documentEventListeners[`window:${type}`].push(callback)
  },
  innerHeight: 812,
  innerWidth: 375,
  location: { origin: "http://example.test" },
}
globalThis.Event = class Event {
  constructor(type) {
    this.type = type
  }
}

const source = await readFile(new URL("../../../app/javascript/admin_next/bulk_edit/original_song_picker.js", import.meta.url), "utf8")
const moduleUrl = `data:text/javascript;base64,${Buffer.from(source).toString("base64")}`
const { setOriginalSongPickerText, setupAdminOriginalSongPickers } = await import(moduleUrl)

test.after(() => {
  globalThis.document = originalDocument
  globalThis.fetch = originalFetch
  globalThis.window = originalWindow
})

test("setupAdminOriginalSongPickers initializes chips from hidden value", () => {
  const fixture = buildPicker({ initialValue: "赤より紅い夢/紅楼" })
  globalThis.document.querySelectorAll = (selector) => (
    selector === "[data-admin-original-song-picker]" ? [fixture.picker] : []
  )

  setupAdminOriginalSongPickers()

  assert.equal(fixture.picker.dataset.adminOriginalSongPickerInitialized, "true")
  assert.equal(fixture.search.attributes["aria-expanded"], "false")
  assert.equal(fixture.valueInput.value, "赤より紅い夢/紅楼")
  assert.deepEqual(fixture.chips.children.map((chip) => chip.textContent), ["赤より紅い夢", "紅楼"])
  assert.deepEqual(fixture.chips.children.map((chip) => chip.dataset.adminOriginalSongStatus), ["valid", "valid"])
})

test("setOriginalSongPickerText resolves selected items and renders candidates for invalid items", async () => {
  const fixture = buildPicker()
  globalThis.fetch = async () => ({
    ok: true,
    json: async () => ({
      items: [
        { exists: true, title: "赤より紅い夢" },
        {
          candidates: [
            { label: "[東方紅魔郷] 紅楼", title: "紅楼" },
          ],
          exists: false,
          title: "紅楼?",
        },
      ],
    }),
  })

  await setOriginalSongPickerText(fixture.search, "赤より紅い夢/紅楼?")

  assert.equal(fixture.search.value, "")
  assert.equal(fixture.valueInput.value, "赤より紅い夢/紅楼?")
  assert.deepEqual(fixture.chips.children.map((chip) => chip.dataset.adminOriginalSongStatus), ["valid", "invalid"])
  assert.equal(fixture.options.hidden, false)
  assert.equal(fixture.search.attributes["aria-expanded"], "true")
  assert.equal(fixture.options.children.length, 1)
  assert.equal(fixture.options.children[0].dataset.adminOriginalSongSelect, "紅楼")
  assert.equal(fixture.options.children[0].dataset.adminOriginalSongCandidateFor, "紅楼?")
  assert.equal(fixture.options.children[0].attributes.role, "option")
  assert.equal(fixture.options.children[0].attributes["aria-selected"], "false")
})

test("selecting an original song candidate returns focus to the search field", async () => {
  const fixture = buildPicker()
  globalThis.document.querySelectorAll = (selector) => (
    selector === "[data-admin-original-song-picker]" ? [fixture.picker] : []
  )
  setupAdminOriginalSongPickers()
  globalThis.fetch = async () => ({
    ok: true,
    json: async () => [{ label: "候補", title: "候補" }],
  })

  fixture.search.value = "候補"
  await fixture.search.dispatch("input")
  fixture.search.focused = false
  await fixture.picker.dispatch("click", { target: fixture.options.children[0] })

  assert.equal(fixture.valueInput.value, "候補")
  assert.equal(fixture.options.hidden, true)
  assert.equal(fixture.search.focused, true)
  assert.deepEqual(fixture.search.focusOptions, { preventScroll: true })
})

test("removing an original song chip returns focus to the search field", async () => {
  const fixture = buildPicker({ initialValue: "削除対象" })
  globalThis.document.querySelectorAll = (selector) => (
    selector === "[data-admin-original-song-picker]" ? [fixture.picker] : []
  )
  setupAdminOriginalSongPickers()

  fixture.search.focused = false
  await fixture.picker.dispatch("click", { target: fixture.chips.children[0] })

  assert.equal(fixture.valueInput.value, "")
  assert.equal(fixture.chips.children.length, 0)
  assert.equal(fixture.search.focused, true)
  assert.deepEqual(fixture.search.focusOptions, { preventScroll: true })
})

test("setOriginalSongPickerText appends to existing selection when append is true", async () => {
  const fixture = buildPicker({ initialValue: "既存曲" })
  globalThis.document.querySelectorAll = (selector) => (
    selector === "[data-admin-original-song-picker]" ? [fixture.picker] : []
  )
  setupAdminOriginalSongPickers()

  globalThis.fetch = async () => ({
    ok: true,
    json: async () => ({
      items: [
        { exists: true, title: "新しい曲" },
      ],
    }),
  })

  await setOriginalSongPickerText(fixture.search, "新しい曲", { append: true })

  assert.equal(fixture.search.value, "")
  assert.equal(fixture.valueInput.value, "既存曲/新しい曲")
  assert.deepEqual(fixture.chips.children.map((chip) => chip.textContent), ["既存曲", "新しい曲"])
  assert.deepEqual(fixture.chips.children.map((chip) => chip.dataset.adminOriginalSongStatus), ["valid", "valid"])
})

test("setOriginalSongPickerText keeps the candidate list closed when showCandidates is false", async () => {
  const fixture = buildPicker({ initialValue: "置き換えられる曲" })
  globalThis.fetch = async () => ({
    ok: true,
    json: async () => ({
      items: [
        { exists: true, title: "赤より紅い夢" },
        { candidates: [{ label: "[東方紅魔郷] 紅楼", title: "紅楼" }], exists: false, title: "紅楼?" },
      ],
    }),
  })

  await setOriginalSongPickerText(fixture.search, "赤より紅い夢/紅楼?", { showCandidates: false })

  assert.equal(fixture.valueInput.value, "赤より紅い夢/紅楼?")
  assert.deepEqual(fixture.chips.children.map((chip) => chip.dataset.adminOriginalSongStatus), ["valid", "invalid"])
  assert.equal(fixture.options.hidden, true)
  assert.equal(fixture.search.attributes["aria-expanded"], "false")
  assert.match(fixture.status.textContent, /（未一致）のチップを押すと候補を探せます/)
  assert.equal(fixture.status.dataset.adminOriginalSongStatusLevel, "error")
})

test("setOriginalSongPickerText clears the songs for an empty line without asking the server", async () => {
  const fixture = buildPicker({ initialValue: "外される曲" })
  globalThis.document.querySelectorAll = (selector) => (
    selector === "[data-admin-original-song-picker]" ? [fixture.picker] : []
  )
  setupAdminOriginalSongPickers()
  let fetched = false
  globalThis.fetch = async () => {
    fetched = true
    return { ok: true, json: async () => ({ items: [] }) }
  }

  await setOriginalSongPickerText(fixture.search, "  ")

  assert.equal(fetched, false)
  assert.equal(fixture.valueInput.value, "")
  assert.equal(fixture.chips.children.length, 0)
  assert.equal(fixture.status.textContent, "原曲を外しました。")
})

test("setupAdminOriginalSongPickers only sets up pickers inside the given root", () => {
  const inside = buildPicker({ initialValue: "中の曲" })
  const outside = buildPicker({ initialValue: "外の曲" })
  const root = { querySelectorAll: (selector) => (selector === "[data-admin-original-song-picker]" ? [inside.picker] : []) }
  globalThis.document.querySelectorAll = (selector) => (
    selector === "[data-admin-original-song-picker]" ? [inside.picker, outside.picker] : []
  )

  setupAdminOriginalSongPickers(root)

  assert.equal(inside.picker.dataset.adminOriginalSongPickerInitialized, "true")
  assert.equal(outside.picker.dataset.adminOriginalSongPickerInitialized, undefined)
})

test("setOriginalSongPickerText serializes concurrent appends", async () => {
  const fixture = buildPicker()
  const requests = []
  globalThis.fetch = (_url, options) => new Promise((resolve) => {
    requests.push({
      resolve,
      text: JSON.parse(options.body).text,
    })
  })

  const firstRequest = setOriginalSongPickerText(fixture.search, "先に追加", { append: true })
  const secondRequest = setOriginalSongPickerText(fixture.search, "後から追加", { append: true })

  for (let attempt = 0; attempt < 5 && requests.length < 1; attempt += 1) await Promise.resolve()
  assert.equal(requests.length, 1)
  assert.equal(requests[0].text, "先に追加")

  requests[0].resolve({
    ok: true,
    json: async () => ({ items: [{ exists: true, title: "先に追加" }] }),
  })
  await firstRequest

  for (let attempt = 0; attempt < 5 && requests.length < 2; attempt += 1) await Promise.resolve()
  assert.equal(requests.length, 2)
  assert.equal(requests[1].text, "後から追加")

  requests[1].resolve({
    ok: true,
    json: async () => ({ items: [{ exists: true, title: "後から追加" }] }),
  })
  await secondRequest

  assert.equal(fixture.valueInput.value, "先に追加/後から追加")
})

test("setOriginalSongPickerText preserves newer input while resolving", async () => {
  const fixture = buildPicker()
  let resolveRequest
  globalThis.fetch = () => new Promise((resolve) => {
    resolveRequest = resolve
  })

  fixture.search.value = "解決対象"
  const request = setOriginalSongPickerText(fixture.search, "解決対象")
  fixture.search.value = "入力中の別の原曲"

  for (let attempt = 0; attempt < 5 && !resolveRequest; attempt += 1) await Promise.resolve()
  resolveRequest({
    ok: true,
    json: async () => ({ items: [{ exists: true, title: "解決対象" }] }),
  })
  await request

  assert.equal(fixture.search.value, "入力中の別の原曲")
})

test("normal multiline paste appends all original songs to the focused picker", async () => {
  const fixture = buildPicker({ initialValue: "既存曲" })
  globalThis.document.querySelectorAll = (selector) => (
    selector === "[data-admin-original-song-picker]" ? [fixture.picker] : []
  )
  setupAdminOriginalSongPickers()
  globalThis.fetch = async (_url, options) => {
    assert.equal(JSON.parse(options.body).text, "新しい曲\n別の曲")
    return {
      ok: true,
      json: async () => ({
        items: [
          { exists: true, title: "新しい曲" },
          { exists: true, title: "別の曲" },
        ],
      }),
    }
  }

  let prevented = false
  let stopped = false
  await fixture.search.dispatch("paste", {
    clipboardData: { getData: () => "新しい曲\n別の曲\n" },
    preventDefault: () => { prevented = true },
    stopPropagation: () => { stopped = true },
  })

  assert.equal(prevented, true)
  assert.equal(stopped, true)
  assert.equal(fixture.valueInput.value, "既存曲/新しい曲/別の曲")
  assert.deepEqual(fixture.chips.children.map((chip) => chip.textContent), ["既存曲", "新しい曲", "別の曲"])
})

test("setOriginalSongPickerText marks text invalid when resolve fails", async () => {
  const fixture = buildPicker()
  const errors = []
  const originalConsoleError = console.error
  console.error = (error) => errors.push(error)
  globalThis.fetch = async () => ({ ok: false, status: 500 })

  try {
    await setOriginalSongPickerText(fixture.search, "存在しない原曲")
  } finally {
    console.error = originalConsoleError
  }

  assert.equal(fixture.search.value, "")
  assert.equal(fixture.valueInput.value, "存在しない原曲")
  assert.equal(fixture.chips.children.length, 1)
  assert.equal(fixture.chips.children[0].dataset.adminOriginalSongStatus, "invalid")
  assert.equal(fixture.options.hidden, true)
  assert.equal(fixture.search.attributes["aria-expanded"], "false")
  assert.equal(errors.length, 1)
})

test("setOriginalSongPickerText exposes an actionable error after a timeout", async () => {
  const originalSetTimeout = globalThis.setTimeout
  const originalClearTimeout = globalThis.clearTimeout
  const originalConsoleError = console.error
  const fixture = buildPicker()
  let timeoutCallback
  let clearedTimeout

  globalThis.setTimeout = (callback, delay) => {
    timeoutCallback = callback
    assert.equal(delay, 15000)
    return "resolve-timeout"
  }
  globalThis.clearTimeout = (timer) => { clearedTimeout = timer }
  console.error = () => {}
  globalThis.fetch = (_url, options) => new Promise((_resolve, reject) => {
    options.signal.addEventListener("abort", () => reject(Object.assign(new Error("aborted"), { name: "AbortError" })))
  })

  try {
    const request = setOriginalSongPickerText(fixture.search, "応答しない原曲")
    for (let attempt = 0; attempt < 5 && !timeoutCallback; attempt += 1) await Promise.resolve()
    assert.ok(timeoutCallback)
    timeoutCallback()
    await request

    assert.equal(fixture.valueInput.value, "応答しない原曲")
    assert.equal(fixture.chips.children[0].dataset.adminOriginalSongStatus, "invalid")
    assert.match(fixture.status.textContent, /候補の取得に失敗しました/)
    assert.equal(clearedTimeout, "resolve-timeout")
  } finally {
    globalThis.setTimeout = originalSetTimeout
    globalThis.clearTimeout = originalClearTimeout
    console.error = originalConsoleError
  }
})

test("original song search exposes an actionable error when options cannot be loaded", async () => {
  const fixture = buildPicker()
  globalThis.document.querySelectorAll = (selector) => (
    selector === "[data-admin-original-song-picker]" ? [fixture.picker] : []
  )
  setupAdminOriginalSongPickers()
  globalThis.fetch = async () => ({ ok: false, status: 503 })

  fixture.search.value = "検索対象"
  await fixture.search.dispatch("input")

  assert.match(fixture.status.textContent, /候補の取得に失敗しました/)
  assert.equal(fixture.status.dataset.adminOriginalSongStatusLevel, "error")
  assert.equal(fixture.search.value, "検索対象")
  assert.equal(fixture.options.hidden, true)
  assert.equal(fixture.search.attributes["aria-expanded"], "false")
})

test("original song search exposes an actionable error after a timeout", async () => {
  const originalSetTimeout = globalThis.setTimeout
  const originalClearTimeout = globalThis.clearTimeout
  const fixture = buildPicker()
  let timeoutCallback
  let clearedTimeout

  globalThis.setTimeout = (callback, delay) => {
    timeoutCallback = callback
    assert.equal(delay, 15000)
    return "options-timeout"
  }
  globalThis.clearTimeout = (timer) => { clearedTimeout = timer }
  globalThis.document.querySelectorAll = (selector) => (
    selector === "[data-admin-original-song-picker]" ? [fixture.picker] : []
  )
  setupAdminOriginalSongPickers()
  globalThis.fetch = (_url, options) => new Promise((_resolve, reject) => {
    options.signal.addEventListener("abort", () => reject(Object.assign(new Error("aborted"), { name: "AbortError" })))
  })

  try {
    fixture.search.value = "応答しない原曲"
    const request = fixture.search.dispatch("input")
    assert.ok(timeoutCallback)
    timeoutCallback()
    await request

    assert.match(fixture.status.textContent, /候補の取得に失敗しました/)
    assert.equal(fixture.status.dataset.adminOriginalSongStatusLevel, "error")
    assert.equal(fixture.search.value, "応答しない原曲")
    assert.equal(clearedTimeout, "options-timeout")
  } finally {
    globalThis.setTimeout = originalSetTimeout
    globalThis.clearTimeout = originalClearTimeout
  }
})

test("original song search explains when no candidates match", async () => {
  const fixture = buildPicker()
  globalThis.document.querySelectorAll = (selector) => (
    selector === "[data-admin-original-song-picker]" ? [fixture.picker] : []
  )
  setupAdminOriginalSongPickers()
  globalThis.fetch = async () => ({ ok: true, json: async () => [] })

  fixture.search.value = "一致しない原曲"
  await fixture.search.dispatch("input")

  assert.equal(fixture.status.textContent, "一致する原曲がありません。")
  assert.equal(fixture.status.dataset.adminOriginalSongStatusLevel, undefined)
  assert.equal(fixture.options.hidden, true)
})

test("original song search treats malformed option data as a retryable error", async () => {
  const fixture = buildPicker()
  globalThis.document.querySelectorAll = (selector) => (
    selector === "[data-admin-original-song-picker]" ? [fixture.picker] : []
  )
  setupAdminOriginalSongPickers()
  globalThis.fetch = async () => ({ ok: true, json: async () => ({ items: [] }) })

  fixture.search.value = "不正な候補データ"
  await fixture.search.dispatch("input")

  assert.match(fixture.status.textContent, /候補の取得に失敗しました/)
  assert.equal(fixture.status.dataset.adminOriginalSongStatusLevel, "error")
  assert.equal(fixture.options.hidden, true)
})

test("Escape closes original song candidates", async () => {
  const fixture = buildPicker()
  globalThis.document.querySelectorAll = (selector) => (
    selector === "[data-admin-original-song-picker]" ? [fixture.picker] : []
  )
  setupAdminOriginalSongPickers()
  globalThis.fetch = async () => ({
    ok: true,
    json: async () => [{ label: "候補", title: "候補" }],
  })

  fixture.search.value = "候補"
  await fixture.search.dispatch("input")
  let prevented = false
  await fixture.search.dispatch("keydown", { key: "Escape", preventDefault: () => { prevented = true } })

  assert.equal(fixture.options.hidden, true)
  assert.equal(fixture.search.attributes["aria-expanded"], "false")
  assert.equal(prevented, true)
})

test("original song search ignores a stale response after a newer query", async () => {
  const fixture = buildPicker()
  globalThis.document.querySelectorAll = (selector) => (
    selector === "[data-admin-original-song-picker]" ? [fixture.picker] : []
  )
  setupAdminOriginalSongPickers()
  const requests = []
  globalThis.fetch = (url, options) => new Promise((resolve) => {
    requests.push({ options, resolve, url })
  })

  fixture.search.value = "古い検索"
  const firstRequest = fixture.search.dispatch("input")
  fixture.search.value = "新しい検索"
  const secondRequest = fixture.search.dispatch("input")

  requests[1].resolve({
    ok: true,
    json: async () => [{ label: "新しい候補", title: "新しい候補" }],
  })
  await secondRequest

  requests[0].resolve({
    ok: true,
    json: async () => [{ label: "古い候補", title: "古い候補" }],
  })
  await firstRequest

  assert.equal(fixture.options.children[0].textContent, "新しい候補")
  assert.match(fixture.status.textContent, /1件の候補があります/)
})

test("original song search ignores a response after the picker is detached", async () => {
  const fixture = buildPicker()
  globalThis.document.querySelectorAll = (selector) => (
    selector === "[data-admin-original-song-picker]" ? [fixture.picker] : []
  )
  setupAdminOriginalSongPickers()
  let resolveRequest
  globalThis.fetch = () => new Promise((resolve) => {
    resolveRequest = resolve
  })

  fixture.search.value = "切断される原曲"
  const request = fixture.search.dispatch("input")
  fixture.picker.isConnected = false
  resolveRequest({
    ok: true,
    json: async () => [{ label: "古い候補", title: "古い候補" }],
  })
  await request

  assert.equal(fixture.options.children.length, 0)
  assert.equal(fixture.status.textContent, "候補を検索しています...")
})
