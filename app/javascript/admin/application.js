// Entry point for the build script in your package.json
import "@rails/ujs"
import Rails from "@rails/ujs"
import { setupAdminBulkEditControls } from "./bulk_edit_controls"
import { setupAdminDeleteConfirmations } from "./delete_confirmation"
import { setupAdminFlash } from "./flash"
import { setupAdminInfiniteScroll } from "./infinite_scroll"
import { setupAdminFilterForms, setupAdminNavigation } from "./navigation"
import { setupAdminFormErrors } from "./form_errors"
import { setupAdminResourceOperations, updateAdminResourceSelectionState } from "./resource_operations"

Rails.start()

document.addEventListener("DOMContentLoaded", setupAdminFlash)
document.addEventListener("DOMContentLoaded", setupAdminDeleteConfirmations)
document.addEventListener("DOMContentLoaded", () => setupAdminInfiniteScroll({ updateSelectionState: updateAdminResourceSelectionState }))
document.addEventListener("DOMContentLoaded", setupAdminBulkEditControls)
document.addEventListener("DOMContentLoaded", setupAdminFormErrors)
document.addEventListener("DOMContentLoaded", () => setupAdminNavigation({ setupPageBehaviors: setupAdminPageBehaviors }))

const setupAdminPageBehaviors = () => {
  setupAdminFilterForms()
  setupAdminInfiniteScroll({ updateSelectionState: updateAdminResourceSelectionState })
  setupAdminBulkEditControls()
  setupAdminResourceOperations()
}

document.addEventListener("DOMContentLoaded", setupAdminResourceOperations)
