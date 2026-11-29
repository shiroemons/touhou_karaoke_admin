import { Controller } from "@hotwired/stimulus"
import { visit } from "@hotwired/turbo"
import { progressStep } from "../lib/progress"

// 実行中の進捗を、部分 HTML（Turbo Frame）の読み直しで追いかける。
// 終わったら画面全体を読み直して結果を出す。タブが裏にある間は読み直さない
export default class extends Controller {
  static targets = ["frame", "status"]
  static values = { url: String, interval: { type: Number, default: 1500 } }

  connect() {
    this.next()
  }

  disconnect() {
    clearTimeout(this.timer)
  }

  // turbo:frame-load。読み上げの 1 文が変わったときだけ書き換える（同じ文を何度も読ませない）
  loaded() {
    const text = this.body?.dataset.adminProgressAnnouncement
    if (text && text !== this.statusTarget.textContent) this.statusTarget.textContent = text
    this.next()
  }

  // 応答に frame がない・通信に失敗した。画面ごと差し替えずに、間をあけてもう一度読む
  retry(event) {
    event.preventDefault()
    this.schedule(this.intervalValue * 4)
  }

  next() {
    const step = progressStep(this.body?.dataset.adminProgress)
    if (step === "poll") this.schedule(this.intervalValue)
    if (step === "finish") visit(window.location.href, { action: "replace" })
  }

  schedule(delay) {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.poll(), delay)
  }

  poll() {
    if (!this.hasFrameTarget) return
    if (document.hidden) {
      document.addEventListener("visibilitychange", () => this.poll(), { once: true })
      return
    }

    if (this.frameTarget.getAttribute("src")) {
      this.frameTarget.reload()
    } else {
      this.frameTarget.src = this.urlValue
    }
  }

  get body() {
    return this.hasFrameTarget ? this.frameTarget.querySelector("[data-admin-progress]") : null
  }
}
