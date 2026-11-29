import { Controller } from "@hotwired/stimulus"
import { setupAdminBulkEditTables } from "../bulk_edit/bulk_edit_table"
import { setupAdminCopyText } from "../bulk_edit/copy_song_title"
import { LeaveGuard } from "../bulk_edit/leave_guard"
import { setupAdminOriginalSongPickers } from "../bulk_edit/original_song_picker"

// 一括編集のフォーム。原曲ピッカー・表の貼り付け・コピーのボタンを有効にし、反映していない入力があるまま
// 画面を移るときは確かめる（反映の確認は confirm-submit が出す）
export default class extends Controller {
  connect() {
    // どれも二重に初期化しない作りなので、Turbo の移動で何度 connect されても重ならない。これは Turbo のキャッシュを
    // 使わないこと（_head の turbo-cache-control: no-cache）に頼っている。キャッシュを使うと、戻ったときの写しの要素には
    // 初期化済みの印（data-*-initialized）だけが残り（リスナーは写されない）、初期化されないまま動かなくなる
    setupAdminOriginalSongPickers(this.element)
    setupAdminBulkEditTables(this.element)
    setupAdminCopyText()
    // 開いたときの値は、ピッカーなどが値を整えたあとで取る
    this.leaveGuard = new LeaveGuard(this.element, document.getElementById("admin-confirm"))
    this.leaveGuard.start()
  }

  disconnect() {
    this.leaveGuard?.stop()
  }
}
