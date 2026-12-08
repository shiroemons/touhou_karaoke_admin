import { Controller } from "@hotwired/stimulus"
import { composingEscape } from "../lib/edit_dialog"

// 候補の問い合わせに添える名前の長さの上限（URL に入れるので、全部は送れない）
const NEAR_LIMIT = 300
// 応答だけが届かず、もう付いていることもある。そのときに新しいサークルを送り直すと、同じ名前があると断られる
const UNKNOWN_RESULT = "付けられたか確かめられませんでした。選んだ内容は残っているので、もう一度押せます。断られたときは、一覧を読み直して確かめてください。"

// 一覧で選んだ行に、まとめて行うことのダイアログ（admin/records/bulk）。開くときに、選んだ行の名前を並べる
// （続きを読み込んだ一覧では、選んだ行が画面の外にある）。一覧の読み直しと通知はサーバーが返す。
// できたら、閉じて done を出し、選んだ行とサークルをその場で空にする。読み直し（morph）に消させると、
// 届くまでの間に選んだ次の行まで消える
export default class extends Controller {
  static targets = ["dialog", "form", "names", "error", "closer"]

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

  // 行のチェックの上の Enter。バーのボタンは一覧の最後にあり、Tab では残りの行を全部通ることになる
  openFromRow(event) {
    if (event.target.type === "checkbox" && this.selected.length > 0) this.open()
  }

  // 送っている間は閉じない（取り消せないので、閉じると「やめたつもりが付いていた」になり、断られた理由も見えない）
  close() {
    if (!this.submitting) this.dialogTarget.close()
  }

  // 変換中の Esc は、変換の取り消しに使う（Chrome は、ダイアログを閉じる要求にもしてしまう）。
  // document で受ける。送っている間は、押したボタンが無効になってフォーカスが外れ、Esc がダイアログに届かない
  // （cancel だけでは、続けて押した 2 回目を止められない）
  keydown(event) {
    if (!this.dialogTarget.open) return

    if (composingEscape(event) || (event.key === "Escape" && this.submitting)) event.preventDefault()
  }

  // Esc 以外の閉じる要求（スマホの戻る操作など）
  cancel(event) {
    if (this.submitting) event.preventDefault()
  }

  // 開いている間は、読み直し（morph）に触らせない。閉じたダイアログに合わせて open だけが外れ、ページ全体が押せなくなる
  keepWhileOpen(event) {
    if (event.target === this.dialogTarget && this.dialogTarget.open) event.preventDefault()
  }

  submitStarted() {
    this.clearError()
    this.setSubmitting(true)
  }

  // サーバーのエラーのページを開かせない（選んだ行とサークルが消える）。断る理由は turbo-stream で来るので、そのまま通す
  holdErrorPage(event) {
    const { fetchResponse } = event.detail
    if (event.target === this.formTarget && !fetchResponse.succeeded && !fetchResponse.contentType?.includes("turbo-stream")) event.preventDefault()
  }

  submitEnded(event) {
    this.setSubmitting(false)
    const { success, fetchResponse } = event.detail
    if (success) {
      this.close()
      this.dispatch("done", { target: this.formTarget })
    } else if (!fetchResponse?.contentType?.includes("turbo-stream")) {
      this.errorTarget.textContent = UNKNOWN_RESULT
    }
  }

  // 同じ理由で続けて断られたときも、読み上げられるように空にしておく
  clearError() {
    this.errorTarget.replaceChildren()
  }

  setSubmitting(submitting) {
    this.submitting = submitting
    this.closerTargets.forEach((button) => { button.disabled = submitting })
  }

  // 行のチェックは枠の中にあり、form 属性でこのフォームにつながっている
  get selected() {
    return Array.from(this.formTarget.elements).filter((element) => element.type === "checkbox" && element.checked)
  }
}
