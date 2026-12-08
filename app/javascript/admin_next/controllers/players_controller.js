import { Controller } from "@hotwired/stimulus"

const VISIBLE_RATIO = 0.25

// 埋め込みのプレーヤー（配信曲の詳細）。1 つ 1MB ほど読むので、画面に見えたものから読み込む。
// loading="lazy" は、画面から千 px 以上先のものまで読むので使わない。一度読み込んだら、画面から外れても外さない
// （聴きながらスクロールすると止まってしまう）
export default class extends Controller {
  static targets = ["player"]

  initialize() {
    this.observer = new IntersectionObserver((entries) => {
      entries.filter((entry) => entry.intersectionRatio >= VISIBLE_RATIO).forEach((entry) => this.load(entry.target))
    }, { threshold: VISIBLE_RATIO })
  }

  // 保存のあとの読み直し（morph）で入れ替わったプレーヤーも、ここで見張る
  playerTargetConnected(player) {
    if (!player.hasAttribute("src")) this.observer.observe(player)
  }

  playerTargetDisconnected(player) {
    this.observer.unobserve(player)
  }

  load(player) {
    this.observer.unobserve(player)
    if (!player.hasAttribute("src")) player.setAttribute("src", player.dataset.playerSrc)
  }

  // 読み直し（morph）は、サーバーの描いた形にない src を消そうとする。消すと再生が止まるので、残す
  // （URL を変えたときは id が変わり、別の要素になる）
  keepSource(event) {
    const { attributeName, mutationType } = event.detail
    if (attributeName === "src" && mutationType === "remove" && this.playerTargets.includes(event.target)) event.preventDefault()
  }
}
