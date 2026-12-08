import { Controller } from "@hotwired/stimulus"

// チェックした行だけを送る表。見出しのチェックで全部を切り替え、選んだ件数を出す。1 件も選んでいなければ、送らせない。
// 操作の対象を選ぶ表（admin/records/_operation_targets）と、一覧の行を選ぶチェック（admin/records/bulk）に付ける。
// 一覧では、1 件でも選んだら下のバー（bar）を出す。行は続きの読み込みや絞り込みで入れ替わるので、出入りのたびに数え直す
export default class extends Controller {
  static targets = ["all", "item", "count", "submit", "bar"]

  // 「戻る」で開いたページには、変えたチェックが残っている
  connect() {
    this.update()
  }

  itemTargetConnected() {
    this.updateLater()
  }

  itemTargetDisconnected() {
    this.updateLater()
  }

  toggleAll({ target }) {
    this.check(target.checked)
  }

  // バーのボタンを押しても、行からフォーカスを外さない。外すと「Enter でも開けます」が消えてバーが縮み、
  // 押している途中でボタンが動いて、押したことにならない
  keepFocus(event) {
    event.preventDefault()
  }

  // バーを隠すと、中のボタンにあったフォーカスが消える。続きから選べるように、最後に選んだ行へ移す
  clear() {
    const last = this.itemTargets.findLast((item) => item.checked)
    const focused = this.barTargets.some((bar) => bar.contains(document.activeElement))
    this.check(false)
    if (focused) last?.focus({ preventScroll: true })
  }

  check(checked) {
    this.itemTargets.forEach((item) => { item.checked = checked })
    this.update()
  }

  // まとめて出入りする行の数だけ、数え直さない
  updateLater() {
    this.pending ??= Promise.resolve().then(() => {
      this.pending = undefined
      this.update()
    })
  }

  update() {
    const total = this.itemTargets.length
    const selected = this.itemTargets.filter((item) => item.checked).length
    this.allTargets.forEach((all) => {
      all.checked = total > 0 && selected === total
      all.indeterminate = selected > 0 && selected < total
    })
    this.countTargets.forEach((count) => { count.textContent = selected.toLocaleString() })
    this.submitTargets.forEach((submit) => { submit.disabled = selected === 0 })
    this.barTargets.forEach((bar) => { bar.hidden = selected === 0 })
  }

  // チェックの上で Enter を押すと、ブラウザはフォームを送る。切り替えるつもりの Enter で、実行させない
  holdEnter(event) {
    if (event.target.type === "checkbox") event.preventDefault()
  }

  // 読み直し（morph）は、チェックをサーバーの描いた形（最初の状態）に戻そうとする。選び直したチェックは残す
  keepChecks(event) {
    if (event.detail.attributeName === "checked" && this.itemTargets.includes(event.target)) event.preventDefault()
  }
}
