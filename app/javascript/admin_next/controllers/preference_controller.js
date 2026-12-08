import { Controller } from "@hotwired/stimulus"
import { rememberPreference } from "../lib/preference"

// 画面の好みを選ぶボタンの組。選ぶとその場で切り替え（selector の要素の属性 attribute に値を入れる。見た目は CSS が決める）、
// 次の画面のために cookie に残す。choice の初めの値はサーバーが cookie から出す
export default class extends Controller {
  static targets = ["button"]
  static values = { cookie: String, choice: String, selector: String, attribute: String }

  choose({ params }) {
    rememberPreference(this.cookieValue, params.choice)
    this.choiceValue = params.choice
  }

  choiceValueChanged(choice) {
    document.querySelector(this.selectorValue)?.setAttribute(this.attributeValue, choice)
    this.buttonTargets.forEach((button) => {
      const pressed = button.dataset.preferenceChoiceParam === choice
      button.setAttribute("aria-pressed", pressed)
      button.classList.toggle("btn-primary", pressed)
      button.classList.toggle("btn-plain", !pressed)
    })
  }
}
