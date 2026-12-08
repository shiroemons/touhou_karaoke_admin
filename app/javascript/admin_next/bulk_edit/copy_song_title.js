import { copyWithToast } from "../lib/clipboard"

export const setupAdminCopyText = () => {
  document.querySelectorAll("[data-admin-copy-text]").forEach((element) => {
    if (element.dataset.adminCopyTextInitialized === "true") return

    element.dataset.adminCopyTextInitialized = "true"
    element.addEventListener("click", async (event) => {
      event.preventDefault()
      await copyWithToast(element.dataset.adminCopyText, element)
    })
  })
}
