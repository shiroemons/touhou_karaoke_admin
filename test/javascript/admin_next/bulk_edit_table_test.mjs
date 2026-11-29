import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import { test } from "node:test"

class FakeElement {
  constructor({ dataset = {}, value = "" } = {}) {
    this.dataset = dataset
    this.eventListeners = {}
    this.parent = undefined
    this.value = value
    this.dispatchedEvents = []
  }

  addEventListener(type, callback) {
    this.eventListeners[type] ||= []
    this.eventListeners[type].push(callback)
  }

  appendChild(child) {
    child.parent = this
    this.children ||= []
    this.children.push(child)
  }

  closest(selector) {
    return matchesSelector(this, selector) ? this : this.parent?.closest(selector)
  }

  dispatch(type, event = {}) {
    ;(this.eventListeners[type] || []).forEach((callback) => callback({ target: this, ...event }))
  }

  dispatchEvent(event) {
    this.dispatchedEvents.push(event.type)
  }

  querySelector(selector) {
    return collectDescendants(this).find((element) => matchesSelector(element, selector))
  }

  querySelectorAll(selector) {
    return collectDescendants(this).filter((element) => matchesSelector(element, selector))
  }
}

const collectDescendants = (element) =>
  (element.children || []).flatMap((child) => [child, ...collectDescendants(child)])

const matchesSelector = (element, selector) => {
  const attributeSelectors = [...selector.matchAll(/\[data-([a-z0-9-]+)(?:="([^"]*)")?\]/g)]
  if (attributeSelectors.length === 0) return false

  return attributeSelectors.every(([, attributeName, expected]) => {
    const property = dataSelectorToProperty(attributeName)
    if (!(property in element.dataset)) return false

    return expected === undefined || element.dataset[property] === expected
  })
}

const dataSelectorToProperty = (name) =>
  name.replace(/-([a-z0-9])/g, (_, character) => character.toUpperCase())

const buildTable = ({ originalSongColumn = false } = {}) => {
  const table = new FakeElement({ dataset: { adminBulkEditTable: "true" } })

  for (let row = 0; row < 2; row += 1) {
    for (let column = 0; column < 3; column += 1) {
      table.appendChild(new FakeElement({
        dataset: {
          adminBulkCell: "true",
          adminBulkColumnIndex: String(column),
          adminBulkRow: String(row),
          ...(originalSongColumn && column === 0 ? { adminOriginalSongSearch: "true" } : {}),
        },
      }))
    }
  }

  return table
}

const originalDocument = globalThis.document
const originalEvent = globalThis.Event
const originalSongPickerCalls = []

globalThis.__setOriginalSongPickerText = (element, value, options) => {
  originalSongPickerCalls.push({ element, value, options })
}
globalThis.Event = class Event {
  constructor(type) {
    this.type = type
  }
}

const source = await readFile(new URL("../../../app/javascript/admin_next/bulk_edit/bulk_edit_table.js", import.meta.url), "utf8")
const moduleSource = source.replace(
  /^import[\s\S]+?from "\.\/original_song_picker"\n/,
  "const setOriginalSongPickerText = globalThis.__setOriginalSongPickerText\n"
)
const moduleUrl = `data:text/javascript;base64,${Buffer.from(moduleSource).toString("base64")}`
const { setupAdminBulkEditTables } = await import(moduleUrl)

test.after(() => {
  delete globalThis.__setOriginalSongPickerText
  globalThis.document = originalDocument
  globalThis.Event = originalEvent
})

test.beforeEach(() => {
  originalSongPickerCalls.length = 0
})

test("setupAdminBulkEditTables pastes TSV values across cells", () => {
  const table = buildTable()
  globalThis.document = {
    querySelectorAll: (selector) => (
      selector === "[data-admin-bulk-edit-table]" ? [table] : []
    ),
  }

  setupAdminBulkEditTables()

  const startCell = table.querySelector(
    '[data-admin-bulk-cell][data-admin-bulk-row="0"][data-admin-bulk-column-index="1"]'
  )
  let prevented = false
  table.dispatch("paste", {
    clipboardData: { getData: () => "a\tb\nc\td\n" },
    preventDefault: () => { prevented = true },
  })

  assert.equal(table.dataset.adminBulkEditInitialized, "true")
  assert.equal(prevented, false)

  table.dispatch("paste", {
    clipboardData: { getData: () => "a\tb\nc\td\n" },
    preventDefault: () => { prevented = true },
    target: startCell,
  })

  assert.equal(prevented, true)
  assert.equal(table.querySelector('[data-admin-bulk-cell][data-admin-bulk-row="0"][data-admin-bulk-column-index="1"]').value, "a")
  assert.equal(table.querySelector('[data-admin-bulk-cell][data-admin-bulk-row="0"][data-admin-bulk-column-index="2"]').value, "b")
  assert.equal(table.querySelector('[data-admin-bulk-cell][data-admin-bulk-row="1"][data-admin-bulk-column-index="1"]').value, "c")
  assert.equal(table.querySelector('[data-admin-bulk-cell][data-admin-bulk-row="1"][data-admin-bulk-column-index="2"]').value, "d")
  assert.deepEqual(
    table.querySelector('[data-admin-bulk-cell][data-admin-bulk-row="1"][data-admin-bulk-column-index="2"]').dispatchedEvents,
    ["input", "change"]
  )
})

test("setupAdminBulkEditTables leaves a paste on an original song cell to the picker", () => {
  const table = buildTable()
  const originalSongCell = table.querySelector(
    '[data-admin-bulk-cell][data-admin-bulk-row="0"][data-admin-bulk-column-index="0"]'
  )
  originalSongCell.dataset.adminOriginalSongSearch = "true"
  globalThis.document = {
    querySelectorAll: (selector) => (
      selector === "[data-admin-bulk-edit-table]" ? [table] : []
    ),
  }

  setupAdminBulkEditTables()
  let prevented = false
  table.dispatch("paste", {
    clipboardData: { getData: () => "1曲目\n2曲目" },
    preventDefault: () => { prevented = true },
    target: originalSongCell,
  })

  assert.equal(prevented, false)
})

test("setupAdminBulkEditTables leaves malformed cell coordinates to the browser", () => {
  const table = buildTable()
  const startCell = table.querySelector(
    '[data-admin-bulk-cell][data-admin-bulk-row="0"][data-admin-bulk-column-index="1"]'
  )
  const nextCell = table.querySelector(
    '[data-admin-bulk-cell][data-admin-bulk-row="0"][data-admin-bulk-column-index="2"]'
  )
  startCell.dataset.adminBulkRow = "not-a-row"
  globalThis.document = {
    querySelectorAll: (selector) => (
      selector === "[data-admin-bulk-edit-table]" ? [table] : []
    ),
  }

  setupAdminBulkEditTables()
  let prevented = false
  table.dispatch("paste", {
    clipboardData: { getData: () => "a\tb" },
    preventDefault: () => { prevented = true },
    target: startCell,
  })

  assert.equal(prevented, false)
  assert.equal(startCell.value, "")
  assert.equal(nextCell.value, "")
})

// Cmd/Ctrl+Shift+V で貼り付けると、原曲欄は 1 行ずつ下の曲へ配る（貼り付けのイベントは Shift を持たないので keydown で見る）
const shortcutKeydown = (target, overrides = {}) => ({ key: "V", metaKey: true, shiftKey: true, target, ...overrides })

const pasteEvent = (target, text) => {
  const event = {
    clipboardData: { getData: () => text },
    prevented: false,
    stopped: false,
    target,
  }
  event.preventDefault = () => { event.prevented = true }
  event.stopPropagation = () => { event.stopped = true }
  return event
}

const setupOriginalSongTable = ({ withStatus = false } = {}) => {
  const root = new FakeElement()
  const status = new FakeElement({ dataset: { adminBulkPasteStatus: "" } })
  status.textContent = ""
  if (withStatus) root.appendChild(status)
  const table = buildTable({ originalSongColumn: true })
  root.appendChild(table)
  setupAdminBulkEditTables(root)
  const cell = (row, column) => table.querySelector(
    `[data-admin-bulk-cell][data-admin-bulk-row="${row}"][data-admin-bulk-column-index="${column}"]`
  )
  return { cell, status, table }
}

test("Cmd+Shift+V on an original song cell gives one line to each row below", () => {
  const { cell, table } = setupOriginalSongTable()

  table.dispatch("keydown", shortcutKeydown(cell(0, 0)))
  const event = pasteEvent(cell(0, 0), "赤より紅い夢\n亡き王女の為のセプテット / 上海紅茶館\n")
  table.dispatch("paste", event)

  assert.equal(event.prevented, true)
  assert.equal(event.stopped, true)
  assert.deepEqual(
    originalSongPickerCalls.map(({ element, value, options }) => [element, value, options]),
    [
      [cell(0, 0), "赤より紅い夢", { showCandidates: false }],
      [cell(1, 0), "亡き王女の為のセプテット / 上海紅茶館", { showCandidates: false }],
    ]
  )
})

test("Ctrl+Shift+V also gives one line to each row, and tab columns go to the cells on the right", () => {
  const { cell, table } = setupOriginalSongTable()

  table.dispatch("keydown", shortcutKeydown(cell(0, 0), { ctrlKey: true, key: "v", metaKey: false }))
  table.dispatch("paste", pasteEvent(cell(0, 0), "赤より紅い夢\thttps://example.test/1\n\thttps://example.test/2"))

  assert.deepEqual(originalSongPickerCalls.map(({ element, value }) => [element, value]), [[cell(0, 0), "赤より紅い夢"], [cell(1, 0), ""]])
  assert.equal(cell(0, 1).value, "https://example.test/1")
  assert.equal(cell(1, 1).value, "https://example.test/2")
})

test("a paste without the shortcut, or with Cmd+V only, is left to the picker", () => {
  const { cell, table } = setupOriginalSongTable()

  const plain = pasteEvent(cell(0, 0), "赤より紅い夢\n上海紅茶館")
  table.dispatch("paste", plain)
  table.dispatch("keydown", shortcutKeydown(cell(0, 0), { shiftKey: false }))
  const withoutShift = pasteEvent(cell(0, 0), "赤より紅い夢\n上海紅茶館")
  table.dispatch("paste", withoutShift)

  assert.equal(plain.prevented, false)
  assert.equal(plain.stopped, false)
  assert.equal(withoutShift.prevented, false)
  assert.equal(originalSongPickerCalls.length, 0)
})

test("the shortcut is forgotten on keyup, focusout, another cell or the next paste", () => {
  const { cell, table } = setupOriginalSongTable()
  const text = "赤より紅い夢\n上海紅茶館"

  table.dispatch("keydown", shortcutKeydown(cell(0, 0)))
  table.dispatch("keyup", { key: "V", target: cell(0, 0) })
  table.dispatch("paste", pasteEvent(cell(0, 0), text))

  table.dispatch("keydown", shortcutKeydown(cell(0, 0)))
  table.dispatch("focusout", { target: cell(0, 0) })
  table.dispatch("paste", pasteEvent(cell(0, 0), text))

  table.dispatch("keydown", shortcutKeydown(cell(0, 0)))
  table.dispatch("paste", pasteEvent(cell(1, 0), text))

  assert.equal(originalSongPickerCalls.length, 0)

  table.dispatch("keydown", shortcutKeydown(cell(0, 0)))
  table.dispatch("paste", pasteEvent(cell(0, 0), text))
  table.dispatch("paste", pasteEvent(cell(0, 0), text))

  assert.equal(originalSongPickerCalls.length, 2)
})

test("the shortcut is forgotten after a second", () => {
  const { cell, table } = setupOriginalSongTable()
  const realNow = performance.now
  let current = 1000
  performance.now = () => current

  try {
    table.dispatch("keydown", shortcutKeydown(cell(0, 0)))
    current += 1001
    const event = pasteEvent(cell(0, 0), "赤より紅い夢\n上海紅茶館")
    table.dispatch("paste", event)

    assert.equal(event.prevented, false)
    assert.equal(originalSongPickerCalls.length, 0)
  } finally {
    performance.now = realNow
  }
})

test("rows that do not fit the page are counted instead of dropped silently", () => {
  const { cell, status, table } = setupOriginalSongTable({ withStatus: true })

  table.dispatch("keydown", shortcutKeydown(cell(0, 0)))
  table.dispatch("paste", pasteEvent(cell(0, 0), "1曲目\n2曲目\n3曲目\n4曲目"))

  assert.equal(originalSongPickerCalls.length, 2)
  assert.equal(status.textContent, "2行に貼り付けました。2行は、このページに行がないので入れていません。")
})
