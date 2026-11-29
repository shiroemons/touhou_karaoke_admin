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

  // 「×」か Esc で閉じる。スマホでは開いた虫眼鏡にフォーカスを戻す。PC では虫眼鏡が見えない（md:hidden）ので、
  // 入力欄に残す（外すとフォーカスが body に落ち、次の Tab がページの先頭からになる）
  close() {
    this.element.classList.remove(this.openClass)
    if (!this.hasToggleTarget || !this.toggleTarget.checkVisibility()) return

    this.inputTarget.blur()
    this.toggleTarget.focus()
  }
}
