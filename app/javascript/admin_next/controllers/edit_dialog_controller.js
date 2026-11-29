import { Controller } from "@hotwired/stimulus"
import { visit } from "@hotwired/turbo"
import { confirmWithDialog } from "../lib/confirm"
import { formValues } from "../bulk_edit/leave_guard"
import { DISCARD_DETAIL, DISCARD_LABEL, DISCARD_MESSAGE, changedSince, closesOnEscape } from "../lib/edit_dialog"

// 編集のダイアログ（admin/ui/_edit_dialog）。編集ボタン（data-turbo-frame で中の枠を指すリンク）が枠に編集ページを読み込ませ、
// その読み込みが始まったら開く。開くのも閉じるのもブラウザの <dialog> に任せる（フォーカスを閉じ込める・閉じたら押したボタンへ戻すのも
// ブラウザがする）。ここで受け持つのは、変えた値を黙って消さないことと、枠の外へ出る応答の扱いだけ。
// 保存できたら、サーバーが詳細ページを読み直させる（turbo-stream の refresh）ので、ここはダイアログを閉じるだけ
export default class extends Controller {
  static targets = ["frame", "loading"]

  // 枠が編集ページを読み込み始めたら、読み込み中の表示にして開く。フォームの送信（target はフォーム）では何もしない
  open(event) {
    if (event.target !== this.frameTarget) return

    this.initial = undefined
    this.frameTarget.replaceChildren(this.loadingTarget.content.cloneNode(true))
    if (!this.element.open) this.element.showModal()
  }

  // フォームを読み込んだら、そのときの値を覚える（閉じるときに、変えたかを比べる）。
  // 保存できなかった（422 で描き直した）ときは覚え直さない（描き直したフォームには、まだ保存していない値が入っている）
  remember() {
    const form = this.form
    if (form && this.initial === undefined) this.initial = formValues(form)
  }

  // 右上の ×・キャンセル・Esc から閉じる。変えた値があれば確かめ、やめたら開いたままにする
  async close() {
    if (this.dirty && !(await this.confirmDiscard())) return
    this.element.close()
  }

  // Esc はここで受け、ブラウザには閉じさせない（keydown を止めると、ブラウザは閉じる要求を出さない）。
  // ブラウザの cancel に任せると、確認を出して止めたあとの 2 回目の Esc が止められず（ユーザーの操作が挟まらないと止められない決まり）、
  // 入れた値が消える
  keydown(event) {
    if (!closesOnEscape(event)) return

    event.preventDefault()
    this.close()
  }

  // Esc 以外の閉じる要求（スマホの戻る操作など）。変えた値があれば止めて確かめる（止められない要求のときは、そのまま閉じる）
  cancel(event) {
    if (!this.dirty || !event.cancelable) return

    event.preventDefault()
    this.close()
  }

  // 保存できたら閉じる（読み直しはサーバーの refresh がする）。保存できなかったときは、エラーを出したフォームのまま開いておく
  closeOnSave(event) {
    if (!event.detail.success) return

    this.initial = undefined
    this.element.close()
  }

  // 枠の中の要求がほかのページへ送られた（記録が消えていた・権限がないなどで、ホームへリダイレクトされた）ときは、
  // ダイアログを閉じ、送られた先をページとして開く（そこにエラーの通知が出る）。どのページにもこの枠があるので、
  // 止めないと、送られた先のページの空の枠がダイアログに入るだけになる
  leaveOnRedirect(event) {
    const { fetchResponse } = event.detail
    if (!fetchResponse?.redirected) return

    event.preventDefault()
    this.leave()
    fetchResponse.responseHTML.then((responseHTML) => {
      visit(fetchResponse.location, { response: { statusCode: fetchResponse.statusCode, redirected: true, responseHTML } })
    })
  }

  // 応答に枠がない（サーバーのエラーのページなど）ときも、ダイアログを閉じて、その応答をページとして開く
  leaveOnMissing(event) {
    event.preventDefault()
    this.leave()
    event.detail.visit(event.detail.response)
  }

  // 閉じたら中身を捨てる（次に開いたとき、前のフォームが見えないように）。src も外す（同じボタンで開き直したときに、読み直させる）
  reset() {
    this.initial = undefined
    this.frameTarget.removeAttribute("src")
    this.frameTarget.replaceChildren()
  }

  leave() {
    this.initial = undefined
    if (this.element.open) this.element.close()
  }

  confirmDiscard() {
    // 確認の文言は押したボタンの dataset から読まれるので、ボタンの代わりを渡す（leave_guard と同じ）
    return confirmWithDialog(document.getElementById("admin-confirm"), DISCARD_MESSAGE, null,
      { dataset: { adminConfirmLabel: DISCARD_LABEL, adminConfirmDetail: DISCARD_DETAIL } })
  }

  get form() {
    return this.frameTarget.querySelector("form")
  }

  get dirty() {
    const form = this.form
    return Boolean(form) && changedSince(this.initial, formValues(form))
  }
}
