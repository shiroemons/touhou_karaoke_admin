import { Controller } from "@hotwired/stimulus"
import { composingEscape } from "../lib/edit_dialog"

// 候補の問い合わせに添える名前の長さの上限（URL に入れるので、全部は送れない）
const NEAR_LIMIT = 300

// 一覧で選んだ行に、まとめて行うことのダイアログ（admin/records/bulk）。開くときに、選んだ行の名前を並べる
// （続きを読み込んだ一覧では、選んだ行が画面の外にある）。できたら閉じる。一覧の読み直しと通知はサーバーが返す
export default class extends Controller {
  static targets = ["dialog", "form", "names", "error"]

  open() {
    this.clearError()
    const selected = this.selected
    this.namesTarget.replaceChildren(...selected.map((item) => {
      const name = document.createElement("li")
      name.className = "break-words"
      name.textContent = item.dataset.name
      return name
    }))
    // 選んだ名前に含まれるサークルを、候補の先頭に出してもらう（circle-picker の near）
    this.formTarget.dataset.circlePickerNearValue = selected.map((item) => item.closest("tr").querySelector(".row-link").textContent).join(" ").slice(0, NEAR_LIMIT)
    this.dialogTarget.showModal()
  }

  close() {
    this.dialogTarget.close()
  }

  // 変換中の Esc は、変換の取り消しに使う（Chrome は、ダイアログを閉じる要求にもしてしまう）
  keydown(event) {
    if (composingEscape(event)) event.preventDefault()
  }

  // 同じ理由で続けて断られたときも、読み上げられるように空にしておく
  clearError() {
    this.errorTarget.replaceChildren()
  }

  submitEnded(event) {
    if (event.detail.success) this.close()
  }

  // 行のチェックは枠の中にあり、form 属性でこのフォームにつながっている
  get selected() {
    return Array.from(this.formTarget.elements).filter((element) => element.type === "checkbox" && element.checked)
  }
}
