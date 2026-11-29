import { setOriginalSongPickerText } from "./original_song_picker"

// Cmd/Ctrl+Shift+V を押してから、この時間のうちに来た貼り付けだけを「各行に配る」貼り付けとみなす
const DISTRIBUTE_PASTE_WINDOW_MS = 1000

const parseBulkEditCoordinate = (value) => {
  const coordinate = Number(value)
  return Number.isInteger(coordinate) && coordinate >= 0 ? coordinate : null
}

const now = () => globalThis.performance?.now?.() ?? Date.now()

// 貼り付けのイベントは Shift の状態を持たないので、直前の keydown で見る。key で見るのは、キーの配列が違っても
// 「V」の位置で取るため。Mac で Cmd を押しているときの大文字小文字の揺れに備えて小文字にそろえる
const isDistributePasteShortcut = (event) => (
  (event.metaKey || event.ctrlKey) &&
    event.shiftKey &&
    !event.isComposing &&
    String(event.key || "").toLowerCase() === "v"
)

const splitPastedRows = (text) => {
  const rows = text.replace(/\r\n/g, "\n").replace(/\r/g, "\n").split("\n")
  if (rows[rows.length - 1] === "") rows.pop()
  return rows
}

// root（一括編集のフォーム）の中の表を有効にする。貼り付けの結果は、表の上の状態の文に 1 つだけ出す
export const setupAdminBulkEditTables = (root = document) => {
  const status = root.querySelector?.("[data-admin-bulk-paste-status]")
  const announce = (message) => {
    if (status) status.textContent = message
  }

  root.querySelectorAll("[data-admin-bulk-edit-table]").forEach((table) => {
    if (table.dataset.adminBulkEditInitialized === "true") return

    table.dataset.adminBulkEditInitialized = "true"
    // 覚えた印は表ごとに持つ（表をまたいだり、画面の移動をまたいだりして残らないように）
    let armed = null
    const disarm = () => { armed = null }

    table.addEventListener("keydown", (event) => {
      if (!isDistributePasteShortcut(event)) return

      const target = event.target.closest?.("[data-admin-bulk-cell]")
      armed = target ? { target, until: now() + DISTRIBUTE_PASTE_WINDOW_MS } : null
    })
    table.addEventListener("keyup", disarm)
    table.addEventListener("focusout", disarm)

    // capture で受けて、原曲欄のピッカー（入力欄に付いている）より先に決める。配るときだけ、ピッカーへ渡さない
    table.addEventListener("paste", (event) => {
      const target = event.target.closest?.("[data-admin-bulk-cell]")
      const distribute = Boolean(armed && target && armed.target === target && now() <= armed.until)
      disarm()
      if (!target) return

      const text = event.clipboardData?.getData("text")
      if (!text || !/[\t\r\n]/.test(text)) return

      // 原曲欄のふつうの貼り付けはピッカーにまかせる（改行ごとの原曲を、その 1 曲へ足す）
      const originalSongCell = target.dataset.adminOriginalSongSearch === "true"
      if (originalSongCell && !distribute) return

      const startRow = parseBulkEditCoordinate(target.dataset.adminBulkRow)
      const startColumn = parseBulkEditCoordinate(target.dataset.adminBulkColumnIndex)
      if (startRow === null || startColumn === null) return

      const pastedRows = splitPastedRows(text)
      if (pastedRows.length === 0) return

      event.preventDefault()
      if (originalSongCell) event.stopPropagation()

      let filledRows = 0
      let overflowRows = 0
      pastedRows.forEach((rowText, rowOffset) => {
        const rowCells = rowText.split("\t").map((value, columnOffset) => [
          value,
          table.querySelector(
            `[data-admin-bulk-cell][data-admin-bulk-row="${startRow + rowOffset}"][data-admin-bulk-column-index="${startColumn + columnOffset}"]`
          ),
        ])
        if (!rowCells[0][1]) {
          overflowRows += 1
          return
        }

        filledRows += 1
        rowCells.forEach(([value, cell]) => {
          if (!cell) return

          // 原曲欄は文字のまま入れず、ピッカーに解決させる（行の中の「/」「,」の区切りも、その曲の原曲として分ける）。
          // その行の原曲は置き換える
          if (cell.dataset.adminOriginalSongSearch === "true") {
            setOriginalSongPickerText(cell, value.trim(), { showCandidates: false })
            return
          }

          cell.value = value
          cell.dispatchEvent(new Event("input", { bubbles: true }))
          cell.dispatchEvent(new Event("change", { bubbles: true }))
        })
      })

      // 黙って捨てると、はみ出した行はチェックにも反映にも乗らないので、件数を出す
      const overflowNote = overflowRows > 0 ? `${overflowRows}行は、このページに行がないので入れていません。` : ""
      announce(pastedRows.length > 1 || overflowRows > 0 ? `${filledRows}行に貼り付けました。${overflowNote}` : "")
    }, { capture: true })
  })
}
