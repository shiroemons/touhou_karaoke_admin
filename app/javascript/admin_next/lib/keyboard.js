// 「/」で検索窓に移るかどうか。文字を入力している場所や修飾キー付きの押下では奪わない
export const shouldFocusSearch = (event) => {
  if (event.key !== "/" || event.defaultPrevented) return false
  if (event.ctrlKey || event.metaKey || event.altKey) return false
  if (event.isComposing) return false

  const target = event.target
  if (!target) return true
  if (target.isContentEditable) return false

  const tagName = (target.tagName || "").toUpperCase()
  return !["INPUT", "TEXTAREA", "SELECT"].includes(tagName)
}
