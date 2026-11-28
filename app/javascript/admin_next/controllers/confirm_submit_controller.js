import { Controller } from "@hotwired/stimulus"
import { confirmWithDialog } from "../lib/confirm"

// Turbo を切ったフォーム（data-turbo="false"）の確認。Turbo は自分が引き受けないフォームの data-turbo-confirm を読まないので、
// 押したボタン（なければフォーム）の data-turbo-confirm を、ここで画面の確認ダイアログ（lib/confirm）に通す。
// 一括編集（POST に 200 で描き直す）と、ファイルを受け取る操作（書き出し・削除の報告）のフォームに付ける。
// Turbo が引き受けるフォームには付けない（Turbo の確認と二重になる）
export default class extends Controller {
  async submit(event) {
    // 確認のあとの送り直し（requestSubmit）は、2 回目なので確かめずに通す
    if (this.confirmedSubmit) {
      this.confirmedSubmit = false
      return
    }

    const form = event.currentTarget ?? this.element
    const submitter = event.submitter
    const message = submitter?.dataset?.turboConfirm ?? form?.dataset?.turboConfirm
    if (!message) return

    event.preventDefault()
    const confirmed = await confirmWithDialog(document.getElementById("admin-confirm"), message, form, submitter)
    if (!confirmed) return

    this.confirmedSubmit = true
    form.requestSubmit(submitter)
  }
}
