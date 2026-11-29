import { Controller } from "@hotwired/stimulus"

// メニューの「取得データ」などの折りたたみ。最初の開閉はサーバーが hidden と aria-expanded で出し、ここは切り替えだけを行う。
// <details> は読み上げソフトによって「ボタン」と伝わらないことがあるので、aria-expanded 付きのボタンにしている
export default class extends Controller {
  static targets = ["button", "panel"]
  static values = { open: Boolean }

  toggle() {
    this.openValue = !this.openValue
    this.panelTarget.hidden = !this.openValue
    this.buttonTarget.setAttribute("aria-expanded", String(this.openValue))
  }
}
