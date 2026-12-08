import { Controller } from "@hotwired/stimulus"
import { navigator as turboNavigator } from "@hotwired/turbo"

// 一覧を下まで読むと、続きを読み込んで足す。次に読む URL も終わりの判断も、足もと（admin/records/_continuation）がサーバーから持ってくる。
// - 見えてくる少し手前で自動で読む。「続きを読み込む」は、自動で読まないとき（失敗のあと・増えた行がなかったとき）にも押せる
// - 読んだ範囲は URL に残す（履歴は増やさない）。詳細を見て戻ると、サーバーが同じ範囲を出し、Turbo が元の位置へ戻す
// - 失敗は自動でやり直さない（つながらない間、読み続けないように）
const READ_AHEAD = "600px"
const HEADERS = { Accept: "text/html", "X-Admin-List-Continuation": "true" }

export default class extends Controller {
  static targets = ["rows", "foot", "part", "more", "retry", "failure", "status"]

  initialize() {
    this.observer = new IntersectionObserver((entries) => {
      if (!this.paused && entries.some((entry) => entry.isIntersecting)) this.load()
    }, { rootMargin: `0px 0px ${READ_AHEAD} 0px` })
  }

  disconnect() {
    this.abort()
    this.observer.disconnect()
  }

  // 枠が新しくなった（条件が変わった）
  rowsTargetConnected() {
    this.paused = false
  }

  // 前の条件の続きを、新しい表に足さない
  rowsTargetDisconnected() {
    this.abort()
  }

  // 足もとは読み込むたびに差し替わる。見張り直すと、まだ見えている間は続けて読む
  moreTargetConnected(link) {
    this.observer.observe(link)
  }

  moreTargetDisconnected(link) {
    this.observer.unobserve(link)
  }

  // ほかの移動や枠の読み直しが始まったら、読みかけをやめる（先の画面に、前の一覧の範囲が残らないように）。
  // 読んでいなくても、枠が新しくなるまで自動では読まない（応答を待つ間にスクロールすると、前の条件の続きを読み始めてしまう）。
  // ダイアログの中の読み込みと送信では、この一覧は変わらない
  cancel(event) {
    if (event.target.closest?.("dialog")) return

    this.paused = true
    this.abort()
  }

  // ダイアログで保存したあとの読み直し（morph）は、表の要素を残したまま中身だけを替える。見張り直して、続きをまた自動で読む
  resume() {
    this.paused = false
    this.moreTargets.forEach((link) => { this.observer.unobserve(link); this.observer.observe(link) })
  }

  abort() {
    if (!this.loading) return

    this.loading.abort()
    this.loading = null
    this.show("waiting")
  }

  async load(event) {
    // 新しいタブで開くなどの操作は、ふつうのリンクとして動かす
    if (event?.metaKey || event?.ctrlKey || event?.shiftKey) return
    event?.preventDefault()
    if (this.loading || !this.hasMoreTarget) return

    const loading = new AbortController()
    const focused = this.footTarget.contains(document.activeElement)
    this.loading = loading
    const url = this.moreTarget.href
    this.show("loading")
    // 続けて失敗すると同じ文になる。空にしておかないと、変わっていないと見なされて読み上げられない
    this.statusTarget.textContent = ""
    try {
      const { rows, foot } = await this.fetchNext(url, loading.signal)
      if (this.loading !== loading) return

      this.loading = null
      this.append(url, rows, foot, { pressed: Boolean(event), focused })
    } catch {
      if (this.loading === loading) this.fail(focused)
    }
  }

  async fetchNext(url, signal) {
    const response = await fetch(url, { headers: HEADERS, cache: "no-store", credentials: "same-origin", signal })
    if (!response.ok) throw new Error(`HTTP ${response.status}`)

    const page = new DOMParser().parseFromString(await response.text(), "text/html")
    const foot = page.querySelector('[data-continuous-list-target="foot"]')
    if (!foot) throw new Error("no continuation in the response")

    return { rows: [...page.querySelectorAll("tr[id]")], foot }
  }

  append(url, rows, foot, { pressed, focused }) {
    // 読んでいる間に行が増えるとページの境目がずれ、出ている行がもう一度来る
    const added = rows.filter((row) => !document.getElementById(row.id))
    this.paused = added.length === 0
    this.rowsTarget.append(...added)
    this.footTarget.replaceWith(foot)
    this.statusTarget.textContent = foot.dataset.announcement
    turboNavigator.history.replace(new URL(url), turboNavigator.history.restorationIdentifier)
    // 足もとにあったフォーカスは、差し替えで消える。押して読んだときは増えた最初の行へ、自動で読んだときは新しい足もとへ移す
    if (pressed && added[0]) added[0].focus({ preventScroll: true })
    else if (pressed || focused) foot.querySelector("a")?.focus({ preventScroll: true })
  }

  fail(focused) {
    this.loading = null
    this.show("failed")
    this.statusTarget.textContent = this.failureTarget.textContent
    if (focused) this.retryTarget.focus({ preventScroll: true })
  }

  show(state) {
    this.partTargets.forEach((part) => { part.hidden = part.dataset.state !== state })
  }
}
