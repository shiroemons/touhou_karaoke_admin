import { Controller } from "@hotwired/stimulus"
import { copyWithToast } from "../lib/clipboard"

// 押すと text をコピーするボタン（配信曲の詳細の URL）
export default class extends Controller {
  static values = { text: String }

  copy() {
    return copyWithToast(this.textValue, this.element)
  }
}
