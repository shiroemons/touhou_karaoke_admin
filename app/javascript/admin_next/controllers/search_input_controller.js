import { Controller } from "@hotwired/stimulus"
import { FOCUS_MARKS, SEARCH_DELAY, enterAction, focusSelectors, inputAction, withQuery } from "../lib/search_input"
import { shouldFocusSearch } from "../lib/keyboard"

// 一覧の検索窓。打ち終わって少し待つか Enter で、結果の枠だけを読み直す（IME の変換中は送らない）。
// 条件を変えるボタンやページ送りを押したときは、打ってある語をその引数に入れ直す。
// 検索窓のない一覧（searchable: false）にも付け、枠を作り直したあとのフォーカスだけを戻す
export default class extends Controller {
  static targets = ["form", "input", "frame", "query"]

  connect() {
    this.composing = false
    this.submitted = this.hasInputTarget ? this.inputTarget.value.trim() : ""
  }

  disconnect() {
    clearTimeout(this.timer)
  }

  compositionStart() {
    this.composing = true
    clearTimeout(this.timer)
  }

  compositionEnd() {
    this.composing = false
    this.schedule(inputAction({ composing: false, value: this.inputTarget.value }))
  }

  input(event) {
    this.schedule(inputAction({ composing: this.composing || event.isComposing, value: this.inputTarget.value }))
  }

  keydown(event) {
    const action = enterAction({ key: event.key, composing: this.composing, isComposing: event.isComposing, keyCode: event.keyCode })
    if (action === "ignore") return

    // 変換確定の Enter でも、ブラウザの暗黙の送信は止める（送るのはこちらで決める）
    event.preventDefault()
    if (action === "submit") this.submit({ force: true })
  }

  blur() {
    this.inputTarget.blur()
  }

  // ダイアログで保存したあとの読み直し（morph）は、検索窓をサーバーの描いた語に戻そうとする。
  // 打っている最中の語と、打ってまだ送っていない語は残す（消えると、残りの文字だけで検索してしまう）
  keepTyped(event) {
    if (event.detail.attributeName !== "value") return

    if (document.activeElement === this.inputTarget || this.inputTarget.value.trim() !== this.submitted) event.preventDefault()
  }

  // 「/」で検索窓へ（一覧ページにはヘッダーの検索窓がないので、ここで拾う。検索窓のない一覧はヘッダーの検索窓に任せる）
  shortcut(event) {
    if (!this.hasInputTarget || !shouldFocusSearch(event)) return

    event.preventDefault()
    this.inputTarget.focus()
    this.inputTarget.select()
  }

  schedule(action) {
    clearTimeout(this.timer)
    if (action === "now") this.submit()
    if (action === "later") this.timer = setTimeout(() => this.submit(), SEARCH_DELAY)
  }

  submit({ force = false } = {}) {
    clearTimeout(this.timer)
    const value = this.inputTarget.value.trim()
    if (!force && value === this.submitted) return

    this.submitted = value
    this.formTarget.requestSubmit()
  }

  // 結果の枠へのリクエスト（検索窓のフォーム自身と、検索語を外すボタンを除く）に、打ってある語を入れ直す
  syncQuery(event) {
    if (!this.hasFrameTarget) return
    const source = event.target
    if ((this.hasFormTarget && source === this.formTarget) || !this.frameTarget.contains(source)) return

    this.rememberFocus()
    if (!this.hasInputTarget || source.closest?.("[data-search-input-skip]")) return

    clearTimeout(this.timer)
    withQuery(event.detail.url, this.inputTarget.value)
    this.submitted = this.inputTarget.value.trim()
  }

  // 枠の中のボタンにフォーカスがあれば（キーボードで押したとき）、枠を作り直したあとに戻す先を覚えておく
  rememberFocus() {
    const active = document.activeElement
    this.focusAfterLoad = active && this.frameTarget.contains(active)
      ? focusSelectors(Object.fromEntries(FOCUS_MARKS.map((name) => [name, active.getAttribute(name)])))
      : null
  }

  // フォーカスが落ちたまま（body）のときだけ戻す。そのあいだに検索窓へ移っていたら触らない
  restoreFocus() {
    const selectors = this.focusAfterLoad
    this.focusAfterLoad = null
    if (!selectors || (document.activeElement && document.activeElement !== document.body)) return

    for (const selector of selectors) {
      const target = this.frameTarget.querySelector(selector)
      if (target) return target.focus({ preventScroll: true })
    }
  }

  // 表の見出しは上に留まるので、下まで読んでから並べ替えられる。新しい結果は先頭から見せる
  showFirstRow() {
    const table = this.frameTarget.querySelector('[role="region"]')
    if (table && table.getBoundingClientRect().top < 0) table.scrollIntoView()
  }

  // 枠が新しくなったら、検索窓を枠の検索語にそろえる（検索語のチップで外したときなど）。打っている最中は触らない
  loaded() {
    this.showFirstRow()
    this.restoreFocus()
    if (!this.hasInputTarget || document.activeElement === this.inputTarget) return

    const query = this.hasQueryTarget ? this.queryTarget.dataset.query : ""
    this.inputTarget.value = query
    this.submitted = query
  }
}
