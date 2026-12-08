import { Controller } from "@hotwired/stimulus"

export const OPEN_DELAY = 500
export const SWITCH_DELAY = 300
export const CLOSE_DELAY = 200
// 位置を合わせられないブラウザでは、画面の右下に出る。リンクから離れているので、マウスが移るのを長めに待つ
export const CLOSE_DELAY_APART = 1000

const ANCHOR_NAME = "--admin-link-preview"
const HOST = "[data-link-preview]"

const closeDelay = () => (globalThis.CSS?.supports?.("position-area", "block-end") ? CLOSE_DELAY : CLOSE_DELAY_APART)

// 外部リンクのプレビュー（admin/ui/_link_preview）。リンクはページのどこにあってもよく、document で受ける。
// - 通り過ぎただけでは読み込まないよう、マウスを乗せ続けるか、キーボードで移って止まったときに出す。タッチでは出さない
// - リンクとプレビューのどちらにもいなくなったら閉じる。閉じるたびに中身を捨てる（音も止まる）
// - 中のプレーヤーを操作したら、マウスが離れても閉じない。Esc・閉じるボタン・外を押したときに閉じる
// - 中身は、サーバーが <template> に入れている。ここではリンクの URL を読まない
export default class extends Controller {
  static targets = ["label", "content"]

  disconnect() {
    this.reset()
  }

  // マウスが入った要素ごとに届く。リンクから中の iframe へ直に入ったときは届かず、リンクにいるままになる（閉じないので、それでよい）
  hover({ pointerType, target }) {
    if (pointerType !== "mouse") return

    this.hovered = this.placeOf(target)
    // マウスで別のリンクに移ったら、キーボードでいたリンクは忘れる（マウスが離れたときに、そちらが開いてしまう）
    if (this.hovered && this.hovered !== this.element && this.hovered !== this.focused) this.focused = undefined
    this.update()
  }

  // ページの外へ出た（どの要素にも入っていない）
  leaveWindow({ pointerType, relatedTarget }) {
    if (pointerType !== "mouse" || relatedTarget) return

    this.hovered = undefined
    this.update()
  }

  focus({ target }) {
    const place = this.placeOf(target)
    this.focused = place === this.element || target.matches(":focus-visible") ? place : undefined
    this.update()
  }

  blur() {
    this.focused = undefined
    this.update()
  }

  // プレビューの外を押したら閉じる。リンクそのものを押したときは、開いたあとにプレビューを出さない
  press({ target }) {
    const place = this.placeOf(target)
    if (place === this.element) return

    const link = place ?? this.link
    this.close()
    this.dismissed = link
  }

  // Esc か閉じるボタン。同じリンクにいる間は、開き直さない
  dismiss() {
    const link = this.link ?? this.waiting
    if (!link) return

    if (this.element.contains(document.activeElement)) link.focus({ preventScroll: true })
    this.close()
    this.dismissed = link
  }

  // 別のページへ移るときと、読み直すとき。マウスとフォーカスがいた所も忘れる
  reset() {
    this.close()
    this.hovered = undefined
    this.focused = undefined
    this.dismissed = undefined
  }

  // ページを読み終わった。地が透明なページ（ミュージックポスト）でも、下の「読み込み中…」が透けないように印を付ける
  loaded({ target }) {
    target.dataset.loaded = ""
  }

  // iframe を断るページ（JOYSOUND）は、別の窓で開く。window.open で小さい窓を頼んでも、Cra や全画面の Chrome はタブで開くので、
  // リンクを Shift+クリックしたことにする（Cra は今のページに重ねた Peek、Chrome は別の窓で開く）。
  // プレビューは閉じる（押したボタンにフォーカスが残り、離れても閉じなくなるため）
  openWindow() {
    this.link.dispatchEvent(new MouseEvent("click", { shiftKey: true }))
    this.dismiss()
  }

  // 枠のない応答（エラー画面など）が返っても、ページをそこへ移さない
  fail(event) {
    event.preventDefault()
    event.target.textContent = "読み込めませんでした"
  }

  close() {
    this.clearTimers()
    if (this.hovered === this.element) this.hovered = undefined
    this.link?.style.removeProperty("anchor-name")
    this.link = undefined
    this.contentTarget.replaceChildren()
    if (this.element.matches(":popover-open")) this.element.hidePopover()
  }

  // いまマウスかキーボードがいる所（リンク・プレビュー・どちらでもない）から、次にすることを決める。
  // 閉じたリンク（dismissed）は、マウスとフォーカスの両方が離れるまで、いないものとして扱う
  update() {
    if (this.hovered !== this.dismissed && this.focused !== this.dismissed) this.dismissed = undefined
    const current = this.hovered ?? this.focused
    const place = current === this.dismissed ? undefined : current
    if (place !== this.waiting) this.stopWaiting()

    if (place === this.element || (place && place === this.link)) {
      this.clearTimers()
    } else if (!place) {
      if (this.link && !this.inUse) this.closeTimer ??= setTimeout(() => this.close(), closeDelay())
    } else if (place !== this.waiting && !this.inUse) {
      this.clearTimers()
      this.waiting = place
      this.openTimer = setTimeout(() => this.open(place), this.link ? SWITCH_DELAY : OPEN_DELAY)
    }
  }

  open(link) {
    this.clearTimers()
    if (!link.isConnected || !this.element.showPopover) return

    const host = link.closest(HOST)
    this.link?.style.removeProperty("anchor-name")
    this.link = link
    link.style.setProperty("anchor-name", ANCHOR_NAME)
    this.labelTarget.textContent = host.dataset.linkPreview
    this.contentTarget.replaceChildren(document.importNode(host.querySelector("template").content, true))
    if (!this.element.matches(":popover-open")) this.element.showPopover()
  }

  // 中のプレーヤーを操作している（押すと、フォーカスが iframe に移る）
  get inUse() {
    return this.contentTarget.contains(document.activeElement)
  }

  placeOf(target) {
    if (this.element.contains(target)) return this.element

    return target.closest?.(HOST)?.querySelector("a")
  }

  stopWaiting() {
    clearTimeout(this.openTimer)
    this.waiting = undefined
  }

  clearTimers() {
    this.stopWaiting()
    clearTimeout(this.closeTimer)
    this.closeTimer = undefined
  }
}
