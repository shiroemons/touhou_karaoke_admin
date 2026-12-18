// Turbo の確認（data-turbo-confirm）を、ブラウザの confirm ではなく <dialog> で出す。
// 見出しは data-turbo-confirm、本文は data-admin-confirm-detail、実行ボタンの名前は data-admin-confirm-label
// （押したボタン → フォームの順に探す）。Esc や外側のクリックで閉じたときは returnValue が空なので、キャンセルとして扱う。
// フォームの「プレビューのみ」にチェックがあるときは、見出しをそのチェックの data-admin-confirm-preview に、
// 本文を data-admin-confirm-preview-detail に替える
// close イベントは閉じた直後のクリックより遅れることがある。前の確認が結果を受け取るまで
// 同じダイアログの returnValue を次の確認と共有しない。
const pendingAnswers = new WeakMap()

export function confirmWithDialog(dialog, message, form, submitter) {
  const preview = form?.querySelector?.("[data-admin-confirm-preview]:checked")?.dataset
  const title = preview?.adminConfirmPreview ?? message
  if (!dialog) return Promise.resolve(window.confirm(title))
  const pending = pendingAnswers.get(dialog)
  if (pending) {
    if (dialog.open) return Promise.resolve(false)
    return pending.then(() => confirmWithDialog(dialog, message, form, submitter))
  }

  const read = (name) => submitter?.dataset?.[name] ?? form?.dataset?.[name]
  dialog.querySelector("[data-admin-confirm-title]").textContent = title
  dialog.querySelector("[data-admin-confirm-detail]").textContent = preview?.adminConfirmPreviewDetail ?? read("adminConfirmDetail") ?? ""
  dialog.querySelector("[data-admin-confirm-ok]").textContent = read("adminConfirmLabel") ?? "実行する"
  dialog.returnValue = ""
  addLightDismissFallback(dialog)

  const answer = new Promise((resolve) => {
    dialog.addEventListener("close", () => {
      pendingAnswers.delete(dialog)
      const confirmed = dialog.returnValue === "confirm"
      dialog.returnValue = ""
      resolve(confirmed)
    }, { once: true })
    dialog.showModal()
  })
  pendingAnswers.set(dialog, answer)
  return answer
}

// closedby="any"（外側のクリックで閉じる）に対応していないブラウザ（Safari）では、外側のクリックを自分で拾って閉じる。
// 外側を押すと target は dialog 自身になる。枠の余白を押したときと分けるため、座標が枠の外かも確かめる。
// 押したのも離したのも外のときだけ閉じる（中で押して外で離すと、click の target が共通の祖先の dialog になるため。
// 文面を選んでいるうちに閉じないように、closedby と同じ振る舞いにそろえる）。
// 閉じたときの returnValue は空なので、キャンセルとして扱われる。同じダイアログに何度も付けない
export function addLightDismissFallback(dialog, supported = typeof HTMLDialogElement !== "undefined" && "closedBy" in HTMLDialogElement.prototype) {
  if (supported || dialog.adminLightDismiss) return
  dialog.adminLightDismiss = true
  const outside = (event) => {
    if (event.target !== dialog) return false
    const rect = dialog.getBoundingClientRect()
    return !(rect.top <= event.clientY && event.clientY <= rect.bottom && rect.left <= event.clientX && event.clientX <= rect.right)
  }
  let pressedOutside = false
  dialog.addEventListener("pointerdown", (event) => { pressedOutside = outside(event) })
  dialog.addEventListener("click", (event) => {
    if (pressedOutside && outside(event)) dialog.close()
    pressedOutside = false
  })
}
