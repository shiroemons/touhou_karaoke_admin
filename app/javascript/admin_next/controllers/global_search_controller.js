import { Controller } from "@hotwired/stimulus"
import { shouldFocusSearch } from "../lib/keyboard"

// ヘッダーの「配信曲を検索」。「/」で入力欄に移り、スマホでは虫眼鏡で入力欄をヘッダーいっぱいに広げる。
// 入力欄のある画面にだけ付ける（一覧ページには付けない）ので、「/」も入力欄のある画面でだけ拾う
export default class extends Controller {
  static targets = ["input", "toggle"]
  static classes = ["open"]

  shortcut(event) {
    if (!shouldFocusSearch(event)) return

    event.preventDefault()
    this.open()
  }

  open() {
    this.element.classList.add(this.openClass)
    this.inputTarget.focus()
  }

  // 「×」か Esc で閉じる。開いた虫眼鏡にフォーカスを戻す
  close() {
    this.element.classList.remove(this.openClass)
    this.inputTarget.blur()
    if (this.hasToggleTarget) this.toggleTarget.focus()
  }
}
