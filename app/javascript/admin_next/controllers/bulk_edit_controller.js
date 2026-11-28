import { Controller } from "@hotwired/stimulus"
import { confirmWithDialog } from "../lib/confirm"
import { setupAdminBulkEditTables } from "../bulk_edit/bulk_edit_table"
import { setupAdminCopyText } from "../bulk_edit/copy_song_title"
import { setupAdminOriginalSongPickers } from "../bulk_edit/original_song_picker"

// 原曲紐付けの一括編集フォーム。原曲ピッカー・表の貼り付け・コピーのボタンを有効にし、反映ボタンの確認を出す。
// フォームは紐付けチェックの結果を POST への 200 で描き直すので、Turbo を切っている。Turbo を切ったフォームでは
// data-turbo-confirm が動かないため、ここで同じ属性を画面の確認ダイアログ（lib/confirm）に通す
export default class extends Controller {
  connect() {
    // どれも二重に初期化しない作りなので、Turbo の移動で何度 connect されても重ならない
    setupAdminOriginalSongPickers()
    setupAdminBulkEditTables()
    setupAdminCopyText()
  }

  async submit(event) {
    // 確認のあとの送り直し（requestSubmit）は、2 回目なので確かめずに通す
    if (this.confirmedSubmit) {
      this.confirmedSubmit = false
      return
    }

    const submitter = event.submitter
    const message = submitter?.dataset?.turboConfirm
    if (!message) return

    event.preventDefault()
    const form = event.currentTarget ?? this.element
    const confirmed = await confirmWithDialog(document.getElementById("admin-confirm"), message, form, submitter)
    if (!confirmed) return

    this.confirmedSubmit = true
    form.requestSubmit(submitter)
  }
}
