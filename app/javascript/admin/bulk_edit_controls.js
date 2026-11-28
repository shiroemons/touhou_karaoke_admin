import { setupAdminAssociationDialogs } from "./association_dialogs"
import { setupAdminBulkEditTables } from "../admin_next/bulk_edit/bulk_edit_table"
import { setupAdminCopyText } from "../admin_next/bulk_edit/copy_song_title"
import { setupAdminOriginalSongPickers } from "../admin_next/bulk_edit/original_song_picker"
import { setupAdminSearchableSelects } from "./searchable_select"

export const setupAdminBulkEditControls = () => {
  setupAdminOriginalSongPickers()
  setupAdminBulkEditTables()
  setupAdminSearchableSelects()
  setupAdminAssociationDialogs()
  setupAdminCopyText()
}
