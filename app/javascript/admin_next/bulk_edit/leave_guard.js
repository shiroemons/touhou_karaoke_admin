import { confirmWithDialog } from "../lib/confirm"

// 一括編集で、反映していない入力があるまま画面を移るときに確かめる（ページ送り・表示対象の切り替え・画面の検索・
// メニューで移ると、表に入れた原曲や URL が黙って消えていた）。
// 変更あり = 開いたときと名前つきの入力の値が違う（貼り付けや原曲ピッカーは JS で値を書き換えるので、入力イベントではなく値で比べる）、
// または フォームに data-admin-bulk-edit-pending がある（反映を待つチェック結果があるときと、チェックがエラーで送った値のまま
// 表を描き直したとき。どちらも表の値はチェックで送ったものなので、比べても差が出ない）
export const LEAVE_MESSAGE = "反映していない入力があります。移動しますか？"
// 表と TSV のどちらに入れた値にも当てはまるように「表に」とは書かない
export const LEAVE_DETAIL = "移動すると、入れた値とチェック結果は消えます。"

export const formValues = (form) => JSON.stringify(Array.from(new FormData(form), ([name, value]) => [name, String(value)]))

// 同じタブで画面を移るリンクの押下か（新しいタブ・ダウンロード・ページ内の移動では入力は消えない）
export const leavesPage = (link, event) => Boolean(link) &&
  !event.defaultPrevented && (event.button ?? 0) === 0 &&
  !(event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) &&
  !link.hasAttribute("download") && [null, "", "_self"].includes(link.getAttribute("target")) &&
  !(link.getAttribute("href") ?? "").startsWith("#")

// 反映のボタンでの送信か（チェックは DB を変えないので、2 回送られても困らない）
export const appliesChanges = (submitter) => submitter?.getAttribute?.("name") === "mode" && submitter?.getAttribute?.("value") === "update"

export class LeaveGuard {
  constructor(form, dialog, { confirm = confirmWithDialog, snapshot = formValues, target = window } = {}) {
    this.form = form
    this.dialog = dialog
    this.confirm = confirm
    this.snapshot = snapshot
    this.target = target
    this.initial = snapshot(form)
    this.leaving = false
  }

  get dirty() {
    return !this.leaving && (this.form.hasAttribute("data-admin-bulk-edit-pending") || this.snapshot(this.form) !== this.initial)
  }

  // リンクと送信は Turbo より先（window の捕捉）で拾う。Turbo は defaultPrevented の押下・送信を扱わない
  start() {
    this.listeners = [
      ["click", (event) => this.click(event), true],
      ["submit", (event) => this.submit(event), true],
      // 自分のフォーム（チェック・反映）が実際に送られるときは、移動の確認を出さない（反映の確認でキャンセルされたら送られない）
      ["submit", (event) => { if (event.target === this.form && !event.defaultPrevented) this.leaving = true }, false],
      // 再読み込み・タブを閉じる・アドレスの打ち込みは、ブラウザの確認にまかせる。ブラウザの「戻る」「進む」は Turbo の履歴の
      // 移動になり、リンクの押下も beforeunload も通らないので止められない（表の上の横スワイプで戻らないように、表の包みの
      // .scroll-shadow は overscroll-behavior-x: contain）
      ["beforeunload", (event) => { if (this.dirty) { event.preventDefault(); event.returnValue = "" } }, false],
      // 送ったあとにブラウザの「戻る」で bfcache から戻ると、leaving が true のまま残り、確認が出なくなる。戻ったら確かめ直す。
      // 開いたときの値は取り直さない（戻った画面の入力は、まだ反映していないものとして確かめる）
      ["pageshow", (event) => { if (event.persisted) this.leaving = false }, false]
    ]
    this.listeners.forEach(([type, listener, capture]) => this.target.addEventListener(type, listener, capture))
  }

  stop() {
    this.listeners?.forEach(([type, listener, capture]) => this.target.removeEventListener(type, listener, capture))
    this.listeners = undefined
  }

  async click(event) {
    const link = event.target?.closest?.("a[href]")
    if (!leavesPage(link, event) || !this.dirty) return

    event.preventDefault()
    if (!(await this.ask())) return
    this.leaving = true
    link.click()
  }

  async submit(event) {
    const form = event.target
    // 反映を送っている間の、2 回目の反映（確認の「反映する」のダブルクリックなど）は止める。フォームは Turbo を切っているので
    // 送信中もボタンが止まらず、2 本目が中間の表の一意の制約にぶつかって、反映は済んでいるのに 500 になる。
    // ボタンを disabled にはしない（mode が送られず、チェックなしの反映になる）。チェックは止めない（ブラウザで送信を止めたときに、
    // チェックからやり直せるように）。フォームの中の確認（confirm-submit）にも届けないので、ここで止める
    if (form === this.form && this.leaving && appliesChanges(event.submitter)) {
      event.preventDefault()
      event.stopPropagation()
      return
    }

    // 自分のフォームと、確認ダイアログの中のフォーム（method="dialog"）は止めない
    if (form === this.form || form?.getAttribute?.("method") === "dialog" || !this.dirty) return

    event.preventDefault()
    if (!(await this.ask())) return
    this.leaving = true
    form.requestSubmit(event.submitter)
  }

  // フォームは渡さない（渡すと、フォームの確認の文言やプレビューの見出しに置き換わる）
  ask() {
    return this.confirm(this.dialog, LEAVE_MESSAGE, null, { dataset: { adminConfirmLabel: "移動する", adminConfirmDetail: LEAVE_DETAIL } })
  }
}
