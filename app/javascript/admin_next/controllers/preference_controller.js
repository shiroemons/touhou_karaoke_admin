import { Controller } from "@hotwired/stimulus"
import { rememberPreference } from "../lib/preference"

// 画面の好みを選ぶボタンの組。選んだものを cookie に残し、その場で切り替える（selector の要素の属性 attribute に値を入れる。
// 見た目は CSS が決める）。selector がなければ残すだけで、サーバーが cookie を読んで描き直す（一覧の続きの出し方）。
// choice の初めの値は、サーバーが cookie から出す
export default class extends Controller {
  static targets = ["button"]
  static values = { cookie: String, choice: String, selector: String, attribute: String }

  choose({ params }) {
    rememberPreference(this.cookieValue, params.choice)
    this.choiceValue = params.choice
  }

  choiceValueChanged(choice) {
    if (this.selectorValue) document.querySelector(this.selectorValue)?.setAttribute(this.attributeValue, choice)
    this.buttonTargets.forEach((button) => {
      const pressed = button.dataset.preferenceChoiceParam === choice
      button.setAttribute("aria-pressed", pressed)
      button.classList.toggle("btn-primary", pressed)
      button.classList.toggle("btn-plain", !pressed)
    })
  }
}
