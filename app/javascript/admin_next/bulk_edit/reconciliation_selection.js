export const highConfidence = item => item.dataset.batchItem === "high"

// 検索中に隠れた項目も含め、ピッカーで確定したチェック状態だけを行に戻す。
export const applyOriginalSelection = (existing, choices) => {
  const additions = []
  for (const input of choices) {
    const current = existing.get(input.value)
    if (current) current.checked = input.checked
    else if (input.checked) additions.push(input)
  }
  return additions
}

export const selectedUrlCount = (items, columns) => {
  const requested = new Set(columns)
  return items.filter(item => item.checked).reduce((count, item) => {
    const available = item.dataset.batchUrls?.split(" ") ?? []
    return count + (item.dataset.adjustedUrls === undefined
      ? available.filter(column => requested.has(column)).length
      : Number(item.dataset.adjustedUrls))
  }, 0)
}

export const selectionState = (items) => {
  const checked = items.filter(item => item.checked)
  return {
    count: checked.length,
    all: checked.length > 0 && checked.length === items.length,
    partial: checked.length > 0 && checked.length < items.length,
    hasHigh: items.some(highConfidence),
    occupied: new Set(checked.flatMap(item => item.dataset.ids?.split(" ") ?? []))
  }
}
