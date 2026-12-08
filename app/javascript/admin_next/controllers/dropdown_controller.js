import { Controller } from "@hotwired/stimulus"

// <details> のドロップダウン（一覧の「＋条件」・操作メニュー・テーマ）。details は自分では閉じないので、
// 外を押すかフォーカスが外へ移ったら閉じ、Esc と中の閉じるボタンでは閉じて開いたボタンへフォーカスを戻す
export default class extends Controller {
  connect() {
    this.closeOutside = (event) => {
      if (this.element.open && !this.element.contains(event.target)) this.element.open = false
    }
    document.addEventListener("click", this.closeOutside)
    document.addEventListener("focusin", this.closeOutside)
  }

  disconnect() {
    document.removeEventListener("click", this.closeOutside)
    document.removeEventListener("focusin", this.closeOutside)
  }

  escape() {
    if (this.element.open) this.close()
  }

  close() {
    this.element.open = false
    this.element.querySelector("summary")?.focus()
  }
}
