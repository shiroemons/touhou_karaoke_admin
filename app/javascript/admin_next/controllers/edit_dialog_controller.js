import { Controller } from "@hotwired/stimulus"
import { visit } from "@hotwired/turbo"
import { confirmWithDialog } from "../lib/confirm"
import { DISCARD_DETAIL, DISCARD_LABEL, DISCARD_MESSAGE, changedSince, closesOnEscape, comparableValues, composingEscape } from "../lib/edit_dialog"

// 編集のダイアログ（admin/ui/_edit_dialog）。編集ボタン（data-turbo-frame で中の枠を指すリンク）が枠に編集ページを読み込ませ、
// その読み込みが始まったら開く。開くのも閉じるのもブラウザの <dialog> に任せる（フォーカスを閉じ込める・閉じたら押したボタンへ戻すのも
// ブラウザがする）。ここで受け持つのは、入れた値を黙って消さないこと・捨てたつもりの値を保存しないことと、枠の外へ出る応答の扱い。
// 保存できたら、サーバーが詳細ページを読み直させる（turbo-stream の refresh）ので、ここはダイアログを閉じるだけ
export default class extends Controller {
  static targets = ["frame", "loading", "closer"]

  // 枠が編集ページを読み込み始めたら、読み込み中の表示にして開く。フォームの送信（target はフォーム）では何もしない
  open(event) {
    if (event.target !== this.frameTarget) return

    this.initial = undefined
    this.setSubmitting(false)
    this.frameTarget.replaceChildren(this.loadingTarget.content.cloneNode(true))
    if (!this.element.open) this.element.showModal()
  }

  // 読み込んだフォームの値を覚える（閉じるときに、変えたかを比べる）。描く前の、サーバーが返したままのフォーム（newFrame）から取る。
  // 描いたあと（turbo:frame-load）に取ると、Turbo が描いてから frame-load を出すまで（数フレーム）の間に打った値を、
  // 開いたときの値にしてしまう。保存できなかった（422 で描き直した）ときは覚え直さない（描き直したフォームには、まだ保存していない値が入っている）
  remember(event) {
    if (this.initial !== undefined) return

    const form = event.detail?.newFrame?.querySelector("form")
    if (form) this.initial = this.valuesOf(form)
  }

  // 右上の ×・キャンセル・Esc から閉じる。変えた値があれば確かめ、やめたら開いたままにする。
  // 保存を送っている間は閉じない（送った値はもう取り消せないので、閉じると「捨てたつもりが保存されていた」になる）
  async close() {
    if (this.submitting) return
    if (this.dirty && !(await this.confirmDiscard())) return

    this.element.close()
  }

  // Esc はここで受け、ブラウザには閉じさせない（keydown を止めると、ブラウザは閉じる要求を出さない）。
  // ブラウザの cancel に任せると、確認を出して止めたあとの 2 回目の Esc が止められず（ユーザーの操作が挟まらないと止められない決まり）、
  // 入れた値が消える。
  // 変換中の Esc は、閉じないうえに、ブラウザの閉じる要求にもさせない（Chrome は keyCode 27 のまま届いた変換中の Esc を、
  // 変換を確定してから閉じる要求にする。確定した文字で「変えた」になり、変換を取り消したつもりが「閉じますか？」と聞かれる）
  keydown(event) {
    if (composingEscape(event)) {
      event.preventDefault()
      return
    }
    if (!closesOnEscape(event)) return

    event.preventDefault()
    this.close()
  }

  // 保存を送っている間の Esc。押したボタンが無効になってフォーカスが外れ、ダイアログの keydown に届かないので、document で止める
  // （cancel だけでは、続けて押した 2 回目を止められない）
  holdEscape(event) {
    if (event.key === "Escape" && this.submitting && this.element.open) event.preventDefault()
  }

  // Esc 以外の閉じる要求（スマホの戻る操作など）。変えた値があるか、保存を送っている間は止めて、close に回す
  // （止められない要求のときは、そのまま閉じる）
  cancel(event) {
    if (!event.cancelable || !(this.submitting || this.dirty)) return

    event.preventDefault()
    this.close()
  }

  // 再読み込み・タブを閉じる・アドレスの打ち込みでは、ブラウザの確認を出す（ダイアログの確認は出せない）
  warnBeforeUnload(event) {
    if (!this.element.open || !this.dirty) return

    event.preventDefault()
    event.returnValue = ""
  }

  submitStarted() {
    this.setSubmitting(true)
  }

  // 保存できたら閉じる（読み直しはサーバーの refresh がする）。保存できなかったときは、エラーを出したフォームのまま開いておく
  submitEnded(event) {
    this.setSubmitting(false)
    if (!event.detail.success || event.target.hasAttribute("data-dialog-preview")) return

    this.initial = undefined
    this.element.close()
  }

  // 保存のあとの読み直し（morph）は、ダイアログが開いている間はダイアログに触らせない。
  // 読み直しが届く前に開き直すと（保存で閉じるとフォーカスは編集ボタンに戻るので、Enter ですぐ開き直せる）、
  // 読み直したページの閉じた空のダイアログに合わせて、開いているダイアログが閉じ、入れかけの値が消える。
  // 閉じているときは読み直しに任せる（閉じたダイアログは、サーバーが描いた形に戻ってよい）
  keepWhileOpen(event) {
    if (event.target === this.element && this.element.open) event.preventDefault()
  }

  // 枠の中の要求がほかのページへ送られた（記録が消えていた・権限がないなどで、ホームへリダイレクトされた）ときは、
  // ダイアログを閉じ、送られた先をページとして開く（そこにエラーの通知が出る）。どのページにもこの枠があるので、
  // 止めないと、送られた先のページの空の枠がダイアログに入るだけになる。
  // 閉じたあとに届いた応答（読み込み中に閉じた）は捨てる（頼んでいないページへ移さない）
  leaveOnRedirect(event) {
    const { fetchResponse } = event.detail
    if (!fetchResponse?.redirected) return

    event.preventDefault()
    if (!this.element.open) return

    this.leave()
    fetchResponse.responseHTML.then((responseHTML) => {
      visit(fetchResponse.location, { response: { statusCode: fetchResponse.statusCode, redirected: true, responseHTML } })
    })
  }

  // 応答に枠がない（サーバーのエラーのページなど）ときも、ダイアログを閉じて、その応答をページとして開く。閉じたあとに届いたものは捨てる
  leaveOnMissing(event) {
    event.preventDefault()
    if (!this.element.open) return

    this.leave()
    event.detail.visit(event.detail.response)
  }

  // 閉じたら中身を捨てる（次に開いたとき、前のフォームが見えないように）。src も外す（同じボタンで開き直したときに、読み直させる）。
  // close の知らせは少し遅れて届くので、その前に開き直していたら、読み込み始めた中身を消さない
  reset() {
    if (this.element.open) return

    this.initial = undefined
    this.setSubmitting(false)
    this.frameTarget.removeAttribute("src")
    this.frameTarget.replaceChildren()
  }

  leave() {
    this.initial = undefined
    if (this.element.open) this.element.close()
  }

  // 送っている間は、閉じるボタン（×・キャンセル）を押せなくする（押しても閉じないことを、見た目と読み上げでも伝える）
  setSubmitting(submitting) {
    this.submitting = submitting
    this.closerTargets.forEach((button) => { button.disabled = submitting })
  }

  confirmDiscard() {
    // 確認の文言は押したボタンの dataset から読まれるので、ボタンの代わりを渡す（leave_guard と同じ）
    return confirmWithDialog(document.getElementById("admin-confirm"), DISCARD_MESSAGE, null,
      { dataset: { adminConfirmLabel: DISCARD_LABEL, adminConfirmDetail: DISCARD_DETAIL } })
  }

  valuesOf(form) {
    return comparableValues(new FormData(form))
  }

  get form() {
    return this.frameTarget.querySelector("form")
  }

  get dirty() {
    const form = this.form
    return Boolean(form) && changedSince(this.initial, this.valuesOf(form))
  }
}
