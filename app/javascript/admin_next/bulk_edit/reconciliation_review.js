const rowOf = item => item.closest("[data-batch-row]")

// 確認用の署名や確認済みチェックは持ち帰らない。一覧の署名で選択内容を改めて検証する。
export function restoreReview(list, items) {
  const originals = new Map(Array.from(list.querySelectorAll("[data-batch-item]"), item => [item.value, item]))
  for (const item of items) {
    const original = originals.get(item.value)
    original.checked = item.checked
    const edit = rowOf(item).querySelector("[data-batch-edit]")
    if (!edit.dataset.open) continue

    const row = rowOf(original)
    const method = edit.querySelector("[data-batch-method]")
    if (method) {
      row.querySelector("[data-batch-method]").replaceWith(method.cloneNode(true))
      continue
    }
    const draft = row.querySelector("[data-batch-draft]")
    const fields = edit.cloneNode(true)
    delete fields.dataset.batchEdit
    delete fields.dataset.open
    fields.hidden = false
    draft.querySelector("fieldset")?.remove()
    draft.append(fields)
  }
}

// 一覧でサービスを明示的に切り替えたときだけ、そのサービスを調整済みの曲にも適用する。
export function syncDraftServices(form, target) {
  if (!target?.closest("[data-batch-bar]")) return
  const changed = target.matches('[data-checklist-target="all"]') ? form.querySelectorAll('[name="columns[]"]') : [target]
  const values = new Map(Array.from(changed, field => [field.value, field.checked]))
  for (const input of form.querySelectorAll('[data-batch-draft] input[name$="[columns][]"]')) {
    if (values.has(input.value)) input.checked = values.get(input.value)
  }
}

export async function requestReview(form, signal) {
  const response = await fetch(form.action, {
    method: "POST", body: new FormData(form), credentials: "same-origin", signal,
    headers: { Accept: "text/html", "X-Reconciliation-Preview": "1" }
  })
  const page = new DOMParser().parseFromString(await response.text(), "text/html")
  const review = page.querySelector("[data-batch-review]")
  if (response.ok && review) return { review }
  const failure = page.querySelector("[data-batch-failure]")
  if (!failure) throw new Error("確認内容を取得できませんでした。通信状態を確認し、もう一度お試しください。")
  const alert = page.querySelector("[data-admin-flash]")
  if (alert) failure.prepend(alert)
  return { failure }
}
