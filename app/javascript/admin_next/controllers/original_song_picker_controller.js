import { Controller } from "@hotwired/stimulus"
import { setupAdminOriginalSongPickers } from "../bulk_edit/original_song_picker"

// 配信曲の詳細の原曲ピッカー。一括編集の bulk-edit コントローラーは、表の貼り付けや離れるときの確認まで動かすので使わない。
// ピッカーは二重に初期化しない作りなので、Turbo の移動で何度 connect されても重ならない
export default class extends Controller {
  connect() {
    setupAdminOriginalSongPickers(this.element)
  }
}
