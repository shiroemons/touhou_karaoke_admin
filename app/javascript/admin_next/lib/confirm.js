// Turbo の確認（data-turbo-confirm）を、ブラウザの confirm ではなく <dialog> で出す。
// 見出しは data-turbo-confirm、本文は data-admin-confirm-detail、実行ボタンの名前は data-admin-confirm-label
// （押したボタン → フォームの順に探す）。Esc や外側のクリックで閉じたときは returnValue が空なので、キャンセルとして扱う
export function confirmWithDialog(dialog, message, form, submitter) {
  if (!dialog) return Promise.resolve(window.confirm(message))

  const read = (name) => submitter?.dataset?.[name] ?? form?.dataset?.[name]
  dialog.querySelector("[data-admin-confirm-title]").textContent = message
  dialog.querySelector("[data-admin-confirm-detail]").textContent = read("adminConfirmDetail") ?? ""
  dialog.querySelector("[data-admin-confirm-ok]").textContent = read("adminConfirmLabel") ?? "実行する"
  dialog.returnValue = ""

  return new Promise((resolve) => {
    dialog.addEventListener("close", () => {
      const confirmed = dialog.returnValue === "confirm"
      dialog.returnValue = ""
      resolve(confirmed)
    }, { once: true })
    dialog.showModal()
  })
}
