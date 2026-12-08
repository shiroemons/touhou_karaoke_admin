import { Controller } from "@hotwired/stimulus"

// チェックした行だけを送る表（admin/records/_operation_targets）。見出しのチェックで全部を切り替え、選んだ件数を実行のボタンに出す。
// 1 件も選んでいなければ、実行させない
export default class extends Controller {
  static targets = ["all", "item", "count", "submit"]

  // 「戻る」で開いたページには、外したチェックが残っている
  connect() {
    this.update()
  }

  toggleAll() {
    this.itemTargets.forEach((item) => { item.checked = this.allTarget.checked })
    this.update()
  }

  update() {
    const total = this.itemTargets.length
    const selected = this.itemTargets.filter((item) => item.checked).length
    this.allTarget.checked = selected === total
    this.allTarget.indeterminate = selected > 0 && selected < total
    this.countTarget.textContent = selected
    this.submitTarget.disabled = selected === 0
  }
}
