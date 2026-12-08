import { Controller } from "@hotwired/stimulus"
import { circleNameKey } from "../lib/circle_name_key"

const SEARCH_DELAY_MS = 150
const REQUEST_TIMEOUT_MS = 15000
const OPTION_CLASS = "flex w-full cursor-pointer items-center gap-2 rounded-md px-2.5 py-2 text-left text-sm min-h-11 aria-selected:bg-base-200 hover:bg-base-200"
const CHIP_CLASS = "badge badge-outline h-auto min-h-8 gap-1 py-1 pe-1"

// アーティストの詳細のサークルピッカー。登録済みのサークルを検索して選び、見つからなければその場で新しく足す。
// - 候補はサーバー（/admin/circles/options）が返す。「新規」の行を出すかどうかもサーバーが決める（同じ名前があれば出さない）
// - 新しいサークルは、ここでは作らない。チップの隠し値（circles[new_names][]）に入れ、保存のときにサーバーが作る
// - キー操作は WAI-ARIA の combobox：↓↑ で候補を動かし（aria-activedescendant）、Enter で選ぶ、Esc で閉じる。
//   Enter は、どれも選んでいないときは先頭の登録済みを選ぶ。「新規」は Enter だけでは足さない（↓↑ で選ぶか押す）
// - IME の変換中のキーは扱わない。Enter でフォームが送られないようにする
export default class extends Controller {
  static targets = ["input", "options", "chips", "status", "submit"]
  // near はアーティスト名。検索語が空のとき、名前が近いサークルを先に出してもらう
  static values = { optionsUrl: String, near: String }

  connect() {
    this.items = []
    this.activeIndex = -1
    this.requestSequence = 0
    this.submitLabel = this.submitTarget.textContent
    // 開いているときだけ閉じる。ダイアログを開くボタンのクリックは、欄にフォーカスが移ったあとでここに届くので、
    // いつも閉じると、始まったばかりの候補の取得まで止めてしまう（欄を離れたときの後始末は blur がする）
    this.closeOnOutsideClick = (event) => {
      if (!this.optionsTarget.hidden && !this.element.contains(event.target)) this.close()
    }
    document.addEventListener("click", this.closeOnOutsideClick)
    this.updateSubmitLabel()
  }

  disconnect() {
    document.removeEventListener("click", this.closeOnOutsideClick)
    clearTimeout(this.searchTimer)
    this.abortController?.abort()
  }

  // フォーカスしたとき（空ならアーティスト名に近いサークルと名前順の先頭）と、打ったときに候補を取り直す。
  // チップの × から検索欄に戻ったときは開かない（スマホで鍵盤と一覧が保存ボタンを隠す）
  search(event) {
    if (event?.type === "focus" && this.returningFocus) return

    clearTimeout(this.searchTimer)
    this.searchTimer = setTimeout(() => this.fetchOptions(), SEARCH_DELAY_MS)
  }

  async fetchOptions() {
    const sequence = ++this.requestSequence
    this.abortController?.abort()
    const controller = new AbortController()
    this.abortController = controller
    const timer = setTimeout(() => controller.abort(), REQUEST_TIMEOUT_MS)
    const query = this.inputTarget.value.trim()
    const url = new URL(this.optionsUrlValue, window.location.origin)
    if (query) url.searchParams.set("q", query)
    else if (this.nearValue) url.searchParams.set("near", this.nearValue)

    try {
      const response = await fetch(url, {
        credentials: "same-origin",
        headers: { Accept: "application/json", "X-Requested-With": "XMLHttpRequest" },
        signal: controller.signal,
      })
      if (!response.ok) throw new Error(`HTTP ${response.status}`)
      const payload = await response.json()
      if (!Array.isArray(payload)) throw new Error("候補の形が正しくありません")
      if (sequence === this.requestSequence) this.render(payload, query)
    } catch (error) {
      if (sequence !== this.requestSequence) return

      console.error(error)
      this.close()
      this.announce("候補の取得に失敗しました。もう一度入力してください。")
    } finally {
      clearTimeout(timer)
    }
  }

  render(payload, query) {
    const selectedIds = new Set(this.selectedIds())
    const selectedKeys = new Set(this.chips().map((chip) => circleNameKey(chip.dataset.name)))
    // 選んである登録済み・同じ名前の新規は、候補から外す
    this.items = payload.filter((item) => (
      item.new ? !selectedKeys.has(circleNameKey(item.name)) : !selectedIds.has(String(item.id))
    ))
    this.activeIndex = -1
    this.optionsTarget.replaceChildren(...this.items.map((item, index) => this.option(item, index)))

    if (this.items.length === 0) {
      this.close()
      this.announce(payload.length > 0 ? "一致するサークルは、すべて選んであります。" : "一致するサークルはありません。")
      return
    }

    this.open()
    const existingCount = this.items.filter((item) => !item.new).length
    const hasNew = this.items.some((item) => item.new)
    if (!query) {
      const nearCount = this.items.filter((item) => item.near).length
      this.announce(nearCount > 0
        ? `アーティスト名に近いサークル${nearCount.toLocaleString()}件を先に、残りを名前順に出しています。入力すると絞り込めます。`
        : "名前順に出しています。入力すると絞り込めます。")
    } else if (existingCount === 0) {
      this.announce("一致するサークルはありません。新しいサークルとして追加できます。")
    } else {
      this.announce(`${existingCount.toLocaleString()}件の候補があります。${hasNew ? "見つからなければ、最後の行で新しく追加できます。" : ""}`)
    }
  }

  option(item, index) {
    const option = document.createElement("li")
    option.id = `${this.optionsTarget.id}-${index}`
    option.setAttribute("role", "option")
    option.setAttribute("aria-selected", "false")
    option.dataset.index = String(index)
    option.className = OPTION_CLASS

    if (item.new) {
      // 新しく足す行は、位置（最後）・区切り線・＋・文字・「新規」の枠で分ける（色だけに頼らない）
      option.className = `${OPTION_CLASS} mt-1 border-t border-base-300 font-semibold`
      option.append(this.span("＋", "shrink-0"), this.span(`「${item.name}」を新しいサークルとして追加`, "min-w-0 flex-1 break-words"),
        this.span("新規", "badge badge-outline badge-sm shrink-0"))
      return option
    }

    option.append(this.span(item.name, "min-w-0 flex-1 break-words"))
    // 先頭に出した理由を見せる（アーティスト名にサークル名が含まれている）
    if (item.near) option.append(this.span("名前が近い", "badge badge-ghost badge-sm shrink-0"))
    // 似た名前を見分けやすいように、付いているアーティストの数を添える
    option.append(this.span(`アーティスト ${Number(item.artists_count || 0).toLocaleString()}`, "shrink-0 text-xs text-muted tabular-nums"))
    return option
  }

  span(text, className) {
    const span = document.createElement("span")
    span.className = className
    span.textContent = text
    return span
  }

  keydown(event) {
    if (event.isComposing || event.keyCode === 229) return

    switch (event.key) {
      case "ArrowDown":
        event.preventDefault()
        if (this.optionsTarget.hidden) {
          this.fetchOptions()
        } else {
          this.activate(Math.min(this.activeIndex + 1, this.items.length - 1))
        }
        break
      case "ArrowUp":
        event.preventDefault()
        if (!this.optionsTarget.hidden) this.activate(Math.max(this.activeIndex - 1, 0))
        break
      case "Enter": {
        // フォームを送らない（保存は「サークルを保存」で）
        event.preventDefault()
        // 押しっぱなしでは選ばない（一覧の行の上の Enter でダイアログを開くと、その続きがここに届く）
        if (event.repeat || this.optionsTarget.hidden) return

        const item = this.activeIndex >= 0 ? this.items[this.activeIndex] : this.items.find((candidate) => !candidate.new)
        if (item) {
          this.select(item)
        } else {
          this.announce("新しく追加するときは、↓ で追加の行を選んで Enter を押してください。")
        }
        break
      }
      case "Escape":
        if (!this.optionsTarget.hidden) {
          event.preventDefault()
          this.close()
        }
        break
    }
  }

  activate(index) {
    if (index < 0 || index >= this.items.length) return

    this.activeIndex = index
    Array.from(this.optionsTarget.children).forEach((option, optionIndex) => {
      option.setAttribute("aria-selected", String(optionIndex === index))
    })
    const active = this.optionsTarget.children[index]
    this.inputTarget.setAttribute("aria-activedescendant", active.id)
    active.scrollIntoView?.({ block: "nearest" })
  }

  // 候補や、候補の下にあるボタンを押しても、検索欄からフォーカスを外さない
  keepFocus(event) {
    event.preventDefault()
  }

  choose(event) {
    const option = event.target.closest("[role=option]")
    if (!option) return

    const item = this.items[Number(option.dataset.index)]
    if (item) this.select(item)
  }

  select(item) {
    this.chipsTarget.append(this.chip(item))
    this.inputTarget.value = ""
    this.close()
    this.inputTarget.focus()
    this.updateSubmitLabel()
    this.announce(item.new ? `「${item.name}」を新しいサークルとして追加しました。保存したときに作ります。` : `「${item.name}」を追加しました。`)
  }

  // _circle_chip.html.erb と同じ形
  chip(item) {
    const chip = document.createElement("li")
    chip.className = item.new ? `${CHIP_CLASS} border-dashed` : CHIP_CLASS
    chip.dataset.circlePickerChip = ""
    chip.dataset.name = item.name
    chip.append(this.span(item.name, "break-words"))
    if (item.new) chip.append(this.span("新規", "text-xs text-muted"))

    const value = document.createElement("input")
    value.type = "hidden"
    value.name = item.new ? "circles[new_names][]" : "circles[ids][]"
    value.value = item.new ? item.name : String(item.id)
    chip.append(value)

    const remove = document.createElement("button")
    remove.type = "button"
    remove.className = "btn btn-ghost btn-xs btn-circle"
    remove.setAttribute("aria-label", `${item.name}を外す`)
    remove.dataset.action = "circle-picker#remove"
    remove.append(this.span("×", ""))
    remove.lastChild.setAttribute("aria-hidden", "true")
    chip.append(remove)
    return chip
  }

  remove(event) {
    const chip = event.target.closest("[data-circle-picker-chip]")
    if (!chip) return

    const name = chip.dataset.name
    chip.remove()
    // チップがなくなったら、改行などの空白だけを残さない（:empty で欄を隠す）
    if (this.chips().length === 0) this.chipsTarget.replaceChildren()
    // ボタンが消えてフォーカスが迷子にならないよう検索欄に戻す。focus は同期で走るので、その間だけ一覧を開かない
    this.returningFocus = true
    this.inputTarget.focus()
    this.returningFocus = false
    this.updateSubmitLabel()
    this.announce(`「${name}」を外しました。`)
  }

  // 選んだサークルと打ちかけの語を空にする（一覧でまとめて付けたあと。次に選ぶ行に、前のサークルを付けない）
  clear() {
    this.chipsTarget.replaceChildren()
    this.inputTarget.value = ""
    this.close()
    this.updateSubmitLabel()
    this.announce("")
  }

  open() {
    this.optionsTarget.hidden = false
    this.inputTarget.setAttribute("aria-expanded", "true")
  }

  close() {
    // 待っている取得も止める（打ってすぐ離れたとき、遅れて返った候補で一覧が開き直さないように）
    clearTimeout(this.searchTimer)
    this.requestSequence += 1
    this.abortController?.abort()
    this.optionsTarget.hidden = true
    this.activeIndex = -1
    this.inputTarget.setAttribute("aria-expanded", "false")
    this.inputTarget.removeAttribute("aria-activedescendant")
  }

  announce(message) {
    this.statusTarget.textContent = message
  }

  chips() {
    return Array.from(this.chipsTarget.querySelectorAll("[data-circle-picker-chip]"))
  }

  selectedIds() {
    return Array.from(this.chipsTarget.querySelectorAll("input[name='circles[ids][]']")).map((input) => input.value)
  }

  // 新しく作るサークルがあるときは、保存のボタンに件数を出す（確認のダイアログは出さない）
  updateSubmitLabel() {
    const newCount = this.chipsTarget.querySelectorAll("input[name='circles[new_names][]']").length
    this.submitTarget.textContent = newCount > 0 ? `${this.submitLabel}（新しいサークル ${newCount} 件を作成）` : this.submitLabel
  }
}
