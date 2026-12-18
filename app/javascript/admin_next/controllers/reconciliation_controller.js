import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["options", "editor", "preview", "originalWarning"]

  connect() {
    this.updateOriginals()
  }

  updateOriginals() {
    if (!this.hasOriginalWarningTarget) return

    const editor = this.editorTarget
    const manual = editor.querySelector('input[value="custom"][name="mode"]:checked')
    const copy = editor.querySelector('input[value="copy"][name="mode"]')
    const missing = Boolean((copy || manual) && !editor.querySelector('input[name="codes[]"]:checked'))
    this.originalWarningTarget.hidden = !missing
    editor.querySelector('button[type="submit"]').disabled = missing
  }

  previewTargetConnected(preview) {
    this.editorTarget.hidden = true
    const heading = preview.querySelector("h2")
    heading.focus({ preventScroll: true })
    heading.scrollIntoView({ block: "start" })
  }

  revise() {
    this.previewTarget.remove()
    this.editorTarget.hidden = false
    this.editorTarget.querySelector("input:not([type=hidden])")?.focus({ preventScroll: true })
    this.editorTarget.scrollIntoView({ block: "start" })
  }

  filter({ target }) {
    const normalize = (text) => text.normalize("NFKC").toLowerCase().replace(/\s/g, "")
    const query = normalize(target.value)
    for (const label of this.optionsTarget.children) {
      // 検索し直しても、選択している原曲は確認・解除できるように残す。
      label.hidden = !label.querySelector("input").checked && !normalize(label.textContent).includes(query)
    }
  }
}
