import { Controller } from "@hotwired/stimulus"
import { setupAdminBulkEditTables } from "../bulk_edit/bulk_edit_table"
import { setupAdminCopyText } from "../bulk_edit/copy_song_title"
import { setupAdminOriginalSongPickers } from "../bulk_edit/original_song_picker"

// 一括編集のフォーム。原曲ピッカー・表の貼り付け・コピーのボタンを有効にする（反映の確認は confirm-submit が出す）
export default class extends Controller {
  connect() {
    // どれも二重に初期化しない作りなので、Turbo の移動で何度 connect されても重ならない
    setupAdminOriginalSongPickers()
    setupAdminBulkEditTables()
    setupAdminCopyText()
  }
}
