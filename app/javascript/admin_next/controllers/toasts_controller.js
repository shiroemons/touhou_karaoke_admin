import { Controller } from "@hotwired/stimulus"

// 通知（トースト）の置き場（admin/ui/_toasts）。サーバーが turbo-stream で足した通知（admin/ui/_toast）を出し、しばらくしたら消す。
// - モーダルのダイアログが開いている間は出さず、閉じてから出す（開いている間、ダイアログの外は読み上げられず、見落とされる。
//   編集のダイアログでは、保存の応答の通知が、ダイアログを閉じるより先に届くことがある）
// - 出すのは新しい 1 件だけ（保存のたびに 1 件で足りる。積むと、どれが今の結果か分からなくなる）
// - マウスが乗っている間と、フォーカスが中にある間は消さない
// - popover がないブラウザでは、置き場を hidden で出し分ける（:popover-open を知らないブラウザでは matches が例外を投げる）
export const TOAST_DURATION = 6000

const supportsPopover = () => typeof HTMLElement !== "undefined" && Object.hasOwn(HTMLElement.prototype, "popover")

export default class extends Controller {
  static targets = ["region", "item", "announcer", "announcerLabel"]

  connect() {
    if (!supportsPopover()) this.regionTarget.hidden = true
  }

  itemTargetConnected(item) {
    this.itemTargets.filter((other) => other !== item).forEach((other) => other.remove())
    this.whenNoModal(() => this.show(item))
  }

  itemTargetDisconnected() {
    if (this.itemTargets.length === 0) this.closeRegion()
  }

  show(item) {
    if (!item.isConnected) return

    this.openRegion()
    // 前の通知を消したとき、フォーカスがあったのに focusout が来ない（消した要素からは来ないことがある）と止めたままになるので、ここで決め直す
    this.paused = this.regionTarget.matches(":hover") || this.regionTarget.contains(document.activeElement)
    this.announce(item.querySelector("[data-toasts-message]")?.textContent.trim() ?? "")
    this.schedule(item)
  }

  // 閉じるボタン。閉じた通知にフォーカスがあったら、置き場に入る前の場所へ戻す（消えた要素にフォーカスを残さない）
  dismiss(event) {
    const item = event.currentTarget.closest("[data-toasts-target~='item']")
    if (!item) return

    const hadFocus = item.contains(document.activeElement)
    item.remove()
    if (hadFocus) this.returnFocusTo?.focus?.()
  }

  pause(event) {
    if (event?.type === "focusin" && !this.regionTarget.contains(event.relatedTarget)) this.returnFocusTo = event.relatedTarget
    this.paused = true
    this.itemTargets.forEach((item) => clearTimeout(item.toastTimer))
  }

  // マウスが離れても、フォーカスが中にあるうちは止めたまま。フォーカスが中で移っただけのときも止めたまま
  resume(event) {
    if (event?.type === "focusout" && this.regionTarget.contains(event.relatedTarget)) return
    if (event?.type === "mouseleave" && this.regionTarget.contains(document.activeElement)) return

    this.paused = false
    this.itemTargets.forEach((item) => this.schedule(item))
  }

  // 保存のあとの読み直し（morph）では、置き場に触らせない
  keep(event) {
    if (event.target === this.element) event.preventDefault()
  }

  schedule(item) {
    clearTimeout(item.toastTimer)
    if (this.paused) return

    item.toastTimer = setTimeout(() => item.remove(), TOAST_DURATION)
  }

  // 読み上げは ariaNotify。ないブラウザでは live region に入れる（同じ文が続いても読まれるよう、いったん空にしてから入れる）
  announce(message) {
    if (!message) return
    if (typeof document.ariaNotify === "function") {
      document.ariaNotify(message)
      return
    }

    this.announcerLabelTarget.hidden = false
    this.announcerTarget.textContent = ""
    requestAnimationFrame(() => { this.announcerTarget.textContent = message })
  }

  // 開いているモーダルのダイアログ（編集のダイアログの上に確認が重なることもある）が、すべて閉じてから呼ぶ
  whenNoModal(callback) {
    const modal = document.querySelector("dialog:modal")
    if (modal) {
      modal.addEventListener("close", () => this.whenNoModal(callback), { once: true })
    } else {
      callback()
    }
  }

  get regionOpen() {
    return supportsPopover() ? this.regionTarget.matches(":popover-open") : !this.regionTarget.hidden
  }

  openRegion() {
    if (this.regionOpen) return
    if (supportsPopover()) {
      this.regionTarget.showPopover()
    } else {
      this.regionTarget.hidden = false
    }
  }

  closeRegion() {
    if (!this.regionOpen) return
    if (supportsPopover()) {
      this.regionTarget.hidePopover()
    } else {
      this.regionTarget.hidden = true
    }
  }
}
