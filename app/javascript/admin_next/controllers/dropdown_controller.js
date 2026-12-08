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
    this.place = this.place.bind(this)
    this.element.addEventListener("toggle", this.place)
  }

  disconnect() {
    document.removeEventListener("click", this.closeOutside)
    document.removeEventListener("focusin", this.closeOutside)
    this.element.removeEventListener("toggle", this.place)
  }

  // 画面の右端の近くで開くと外へ出るので、出る分だけ左へ寄せる（「＋条件」の位置は、幅と絞り込みの数で変わる）
  place() {
    const menu = this.element.querySelector(".dropdown-content")
    menu.style.marginInlineStart = ""
    if (!this.element.open) return

    const over = menu.getBoundingClientRect().right - document.documentElement.clientWidth
    if (over > 0) menu.style.marginInlineStart = `${-over - 16}px`
  }

  escape() {
    if (this.element.open) this.close()
  }

  close() {
    this.element.open = false
    this.element.querySelector("summary")?.focus()
  }
}
