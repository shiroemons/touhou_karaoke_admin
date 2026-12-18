import { Controller } from "@hotwired/stimulus"
import { LeaveGuard } from "../bulk_edit/leave_guard"
import { requestReview, restoreReview, syncDraftServices } from "../bulk_edit/reconciliation_review"
import { applyOriginalSelection, highConfidence, selectedUrlCount, selectionState } from "../bulk_edit/reconciliation_selection"
import { confirmWithDialog } from "../lib/confirm"

const rowOf = (element) => element.closest("[data-batch-row]")
const enable = (field, active) => {
  field.disabled = !active
  field.hidden = !active
}

class SelectionGuard extends LeaveGuard {
  click(event) {
    if (event.target.closest?.('a[data-turbo-frame="admin-edit-dialog-frame"]')) return
    return super.click(event)
  }

  // 確定と一覧の再選択は専用の確認ダイアログを持つ。
  submit(event) {
    if (event.target.id === "exclude-pair") {
      event.target.dataset.turboConfirm = this.dirty ? "一括選択を解除し、別の楽曲として除外しますか？" : "別の楽曲として除外しますか？"
      return
    }
    if (event.target.closest("#admin-edit-dialog")) {
      if (this.dirty && event.target.hasAttribute("data-turbo-confirm")) {
        event.target.dataset.adminConfirmDetail = "この組だけを反映し、一覧の一括選択を解除します。"
      }
      return
    }
    if (["batch-apply", "batch-reselect"].includes(event.target.id)) return
    return super.submit(event)
  }
}

export default class extends Controller {
  connect() {
    this.list = this.element.querySelector("[data-batch-list]")
    this.dialog = document.getElementById("admin-confirm")
    this.activate()
  }

  activate() {
    this.form = this.element.querySelector("[data-batch-selection], [data-batch-preview]") || this.element
    this.preview = this.form.hasAttribute("data-batch-preview")
    this.filtered = false
    this.pending = false
    this.items = Array.from(this.element.querySelectorAll("[data-batch-item]"))
    this.element.querySelectorAll("[data-batch-controls]").forEach(node => { node.hidden = false })
    this.guard = new SelectionGuard(this.form, this.dialog, {
      snapshot: () => this.pending || (this.list && this.preview) ? "pending" : "",
      confirm: () => confirmWithDialog(this.dialog, this.preview ? "選択と調整を破棄して移動しますか？" : "選択を解除して移動しますか？",
        null, { dataset: { adminConfirmLabel: "移動する" } })
    })
    this.guard.initial = ""
    this.guard.start()
    this.onSubmit = event => {
      if (event.defaultPrevented || !["batch-apply", "batch-reselect", "exclude-pair"].includes(event.target.id)) return
      if (this.guard.leaving) {
        event.preventDefault()
        return
      }
      this.guard.leaving = true
      if (event.target.id === "batch-apply") event.submitter.textContent = "反映中…"
    }
    window.addEventListener("submit", this.onSubmit)
    this.update()
  }

  disconnect() {
    this.loading?.abort()
    this.deactivate()
  }

  deactivate() {
    this.guard.stop()
    window.removeEventListener("submit", this.onSubmit)
  }

  async loadReview(submitter) {
    if (this.loading) return
    this.element.querySelector("[data-batch-failure]")?.remove()
    const controller = new AbortController()
    this.loading = controller
    const form = this.form
    if (!this.preview) {
      // 戻ると調整済みの行が高くなるため、スクロール量だけでなく見ていたカードの位置を覚える。
      this.listScroll = window.scrollY
      this.anchor = [...this.list.querySelectorAll("article")].find(row => row.getBoundingClientRect().bottom > 64)
      this.anchorTop = this.anchor?.getBoundingClientRect().top
    }
    const label = submitter && [...submitter.childNodes]
    form.inert = true
    form.setAttribute("aria-busy", "true")
    if (submitter) submitter.textContent = "確認中…"
    try {
      const { review, failure } = await requestReview(form, controller.signal)
      if (controller.signal.aborted) return
      if (failure) {
        this.showFailure(failure)
        return
      }
      if (this.preview) restoreReview(this.list, this.items)
      this.switchView(review)
    } catch (error) {
      if (controller.signal.aborted) return
      const alert = document.createElement("p")
      alert.className = "alert alert-error"
      alert.setAttribute("role", "alert")
      alert.textContent = "確認できませんでした。入力は残っています。" + error.message
      this.showFailure(alert)
    } finally {
      this.loading = null
      form.inert = false
      form.removeAttribute("aria-busy")
      if (submitter) submitter.replaceChildren(...label)
    }
  }

  showFailure(node) {
    node.dataset.batchFailure = ""
    node.tabIndex = -1
    this.element.prepend(node)
    node.focus()
  }

  switchView(view) {
    this.deactivate()
    this.element.replaceChildren(view)
    this.activate()
    const focus = this.preview ? view.querySelector("h1") : view.querySelector("[data-batch-bar] button[type=submit]")
    focus?.focus({ preventScroll: true })
    if (this.preview) window.scrollTo(0, 0)
    else if (this.anchor) window.scrollBy(0, this.anchor.getBoundingClientRect().top - this.anchorTop)
    else window.scrollTo(0, this.listScroll)
  }

  reselect() {
    restoreReview(this.list, this.items)
    this.switchView(this.list)
  }

  filter(event) {
    const button = event.currentTarget
    const filters = {
      all: () => true,
      attention: item => !highConfidence(item),
      removal: item => rowOf(item).dataset.removal === "true"
    }
    const matches = filters[button.dataset.batchFilter]
    for (const item of this.items) rowOf(item).hidden = !matches(item)
    for (const option of this.form.querySelectorAll("[data-batch-filter]")) {
      option.setAttribute("aria-pressed", option === button)
      option.classList.toggle("btn-neutral", option === button)
      option.classList.toggle("btn-plain", option !== button)
    }
    this.filtered = this.items.some(item => rowOf(item).hidden)
    this.update()
  }

  showAll() {
    const button = this.form.querySelector('[data-batch-filter="all"]')
    button.click()
    button.focus()
  }

  nextRequired() {
    const check = this.form.querySelector('input[form="batch-apply"]:required:not(:checked):enabled')
    if (!check) return
    if (rowOf(check).hidden) this.showAll()
    check.focus({ preventScroll: true })
    check.scrollIntoView({ block: "center" })
  }

  toggleAll(event) {
    this.select(() => event.currentTarget.checked)
  }

  toggleCard(event) {
    if (event.defaultPrevented || event.button !== 0 || event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return
    if (event.target.closest("a, button, label, input, select, textarea, details, fieldset, [data-batch-error]")) return
    if (window.getSelection()?.isCollapsed === false) return

    // ラベルと同じ変更イベントを発火させ、件数や競合する組の選択可否も更新する。
    event.currentTarget.querySelector("[data-batch-item]:enabled")?.click()
  }

  async high() {
    const lost = this.items.filter(item => item.checked && !highConfidence(item))
    if (lost.length && !await confirmWithDialog(this.dialog, lost.length + "件を外し、信頼度 高だけを選択しますか？")) return
    this.select(highConfidence)
  }

  clear() {
    this.items.find(item => item.checked)?.focus()
    this.select(() => false)
  }

  select(predicate) {
    for (const item of this.items) item.checked = predicate(item)
    this.update()
  }

  update(event) {
    const state = selectionState(this.items)
    if (!this.preview) syncDraftServices(this.form, event?.target)
    for (const item of this.items) this.updateRow(item, state.occupied)
    this.element.querySelectorAll("[data-batch-count]").forEach(node => { node.textContent = state.count })
    if (this.preview) {
      this.pending = this.pending || state.count !== this.items.length
      const apply = this.element.querySelector("[data-batch-apply]")
      const recheck = this.element.querySelector("[data-batch-recheck]")
      enable(apply, !this.pending && !this.filtered)
      this.form.querySelector("[data-batch-filter-note]").hidden = !this.filtered
      this.form.querySelector("[data-batch-reset]").hidden = !this.filtered
      enable(recheck, this.pending)
      recheck.disabled = !state.count
      this.element.querySelector("[data-batch-pending]").hidden = !this.pending
      if (this.pending) {
        for (const check of this.element.querySelectorAll('input[form="batch-apply"]')) {
          check.checked = false
          check.disabled = true
        }
      }
      const next = this.form.querySelector("[data-batch-next]")
      const remaining = this.form.querySelectorAll('input[form="batch-apply"]:required:not(:checked):enabled').length
      next.hidden = !remaining
      next.textContent = "未確認へ（" + remaining + "件）"
    } else {
      this.pending = state.count > 0
      const bar = this.element.querySelector("[data-batch-bar]")
      if (bar) bar.hidden = !state.count
      const all = this.element.querySelector("[data-batch-all]")
      if (all) {
        all.checked = state.all
        all.indeterminate = state.partial
        this.element.querySelector("[data-batch-high]").hidden = !state.hasHigh || this.items.every(highConfidence)
        const columns = bar.querySelector('[name="columns[]"]')
          ? Array.from(bar.querySelectorAll('[name="columns[]"]:checked'), input => input.value)
          : this.items.flatMap(item => item.dataset.batchUrls.split(" "))
        const count = selectedUrlCount(this.items, columns)
        this.element.querySelector("[data-batch-services]").textContent = columns.length || count ? "URL " + count + "件" : "原曲のみ"
      }
    }
  }

  updateRow(item, occupied) {
    const row = rowOf(item)
    const edit = row.querySelector("[data-batch-edit]")
    const method = row.querySelector("[data-batch-method]")
    const error = row.querySelector("[data-batch-error]")
    const draft = row.querySelector("[data-batch-draft] fieldset")
    if (draft) {
      draft.disabled = !item.checked
      draft.parentElement.hidden = !item.checked
      item.dataset.adjustedUrls = draft.querySelectorAll('input[name$="[columns][]"]:checked').length
    }
    if (error) error.hidden = true
    if (edit) {
      const editing = Boolean(edit.dataset.open)
      enable(edit, editing && item.checked)
      row.querySelector("[data-batch-diff]").hidden = !item.checked || editing
      row.querySelector("[data-batch-adjust]").hidden = editing || !item.checked
    }
    if (!method) return
    if (!edit) {
      item.disabled = !item.checked && item.dataset.ids.split(" ").some(id => occupied.has(id))
      const note = row.querySelector("[data-batch-blocked]")
      note.hidden = !item.disabled
      if (item.disabled) {
        const other = this.items.find(input => input.checked && input.dataset.ids.split(" ").some(id => item.dataset.ids.split(" ").includes(id)))
        note.textContent = "同じ配信曲を含むため、先に「" + rowOf(other).querySelector("a.link").textContent + "」の選択を解除してください。"
      }
    }
    enable(method, item.checked && (!edit || !edit.disabled))
    const mode = method.querySelector("input[type=radio]:checked")?.value
    enable(method.querySelector("[data-batch-custom]"), !method.disabled && mode === "custom")
    const direction = method.querySelector("[data-batch-direction]")
    direction.textContent = direction.dataset[mode] ?? (mode ? "" : "この組の統一方法を選んでください。")
  }

  adjust(event) {
    const edit = rowOf(event.currentTarget).querySelector("[data-batch-edit]")
    edit.dataset.open = "true"
    this.pending = true
    this.update()
    edit.querySelector("input:not([type=hidden])")?.focus()
  }

  validate(event) {
    if (!this.items.some(item => item.checked) || (this.preview && !this.pending)) {
      event.preventDefault()
      return
    }
    for (const item of this.items.filter(item => item.checked)) {
      const row = rowOf(item)
      const edit = row.querySelector("[data-batch-edit]")
      if (edit?.disabled) continue
      const mode = row.querySelector("input[type=radio]:checked")?.value
      const missingMode = row.querySelector("[data-batch-method]") && !mode
      const draft = row.querySelector("[data-batch-draft]")
      const codes = row.querySelectorAll('input[name$="[codes][]"]')
      const missingCodes = (mode === "custom" || (!mode && codes.length)) && !row.querySelector('input[name$="[codes][]"]:checked')
      const missingUrls = row.querySelector('input[type=hidden][value="urls"]') && !row.querySelector('input[name$="[columns][]"]:checked')
      if (!missingMode && !missingCodes && !missingUrls) continue
      event.preventDefault()
      if (row.hidden) this.showAll()
      if (draft) draft.open = true
      const error = row.querySelector("[data-batch-error]")
      error.textContent = missingMode ? "統一方法を選んでください。" : missingUrls ? "URLを1件以上選んでください。" : "原曲を1曲以上選んでください。"
      error.hidden = false
      error.focus()
      return
    }
    if (this.list) {
      event.preventDefault()
      this.loadReview(event.submitter)
    }
  }

  openPicker(event) {
    const button = event.currentTarget
    const custom = button.closest("[data-batch-custom]")
    const picker = document.getElementById("batch-originals")
    const existing = new Map(Array.from(custom.querySelectorAll("input"), input => [input.value, input]))
    const search = picker.querySelector("input[type=search]")
    search.value = ""
    const choices = picker.querySelectorAll("input[type=checkbox]")
    for (const input of choices) {
      input.checked = existing.get(input.value)?.checked ?? false
      input.parentElement.hidden = false
    }
    // close は再度開いた後に届くことがある。確定した瞬間に、今回開いた行だけに反映する。
    picker.querySelector("form").onsubmit = event => {
      if (event.submitter?.value !== "add") return
      for (const input of applyOriginalSelection(existing, choices)) {
        const label = input.parentElement.cloneNode(true)
        label.querySelector("input").name = "rows[" + button.dataset.batchAdd + "][codes][]"
        custom.querySelector("[data-batch-extras]").append(label)
      }
      this.update()
    }
    picker.showModal()
  }
}
