import { Controller } from "@hotwired/stimulus"

// 開いたメニューと、画面の右端の間に残すすき間（px）
const EDGE_GAP = 8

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

  // 画面の右端の近くで開くと外へ出るので、出る分だけ左へ寄せる（「＋条件」の位置は、幅と絞り込みの数で変わる）。
  // 開くときは小さい形から広がるので、メニューの見た目の大きさ（getBoundingClientRect）では測らない。
  // スマホで画面の下に出すシートは、画面に固定していて（offsetParent がない）はみ出さないので、寄せない
  place() {
    const menu = this.element.querySelector(".dropdown-content")
    menu.style.marginInlineStart = ""
    const parent = menu.offsetParent
    if (!this.element.open || !parent) return

    const right = parent.getBoundingClientRect().left + menu.offsetLeft + menu.offsetWidth
    const over = right + EDGE_GAP - document.documentElement.clientWidth
    if (over > 0) menu.style.marginInlineStart = `${-over}px`
  }

  escape() {
    if (this.element.open) this.close()
  }

  close() {
    this.element.open = false
    this.element.querySelector("summary")?.focus()
  }
}
