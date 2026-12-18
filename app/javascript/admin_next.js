// 管理画面の JS の入口。Turbo と Stimulus だけを読み込む（確認ダイアログは data-turbo-confirm。rails-ujs の data-confirm は効かない）
import { config, session } from "@hotwired/turbo"
import { Application } from "@hotwired/stimulus"
import { confirmWithDialog } from "./admin_next/lib/confirm"
import BulkEditController from "./admin_next/controllers/bulk_edit_controller"
import ChecklistController from "./admin_next/controllers/checklist_controller"
import CirclePickerController from "./admin_next/controllers/circle_picker_controller"
import ClipboardController from "./admin_next/controllers/clipboard_controller"
import ConfirmSubmitController from "./admin_next/controllers/confirm_submit_controller"
import ContinuousListController from "./admin_next/controllers/continuous_list_controller"
import DisclosureController from "./admin_next/controllers/disclosure_controller"
import DropdownController from "./admin_next/controllers/dropdown_controller"
import EditDialogController from "./admin_next/controllers/edit_dialog_controller"
import GlobalSearchController from "./admin_next/controllers/global_search_controller"
import LinkPreviewController from "./admin_next/controllers/link_preview_controller"
import OriginalSongPickerController from "./admin_next/controllers/original_song_picker_controller"
import PlayersController from "./admin_next/controllers/players_controller"
import PreferenceController from "./admin_next/controllers/preference_controller"
import ProgressPollController from "./admin_next/controllers/progress_poll_controller"
import ReconciliationController from "./admin_next/controllers/reconciliation_controller"
import ReconciliationBatchController from "./admin_next/controllers/reconciliation_batch_controller"
import SearchInputController from "./admin_next/controllers/search_input_controller"
import SelectionDialogController from "./admin_next/controllers/selection_dialog_controller"
import ToastsController from "./admin_next/controllers/toasts_controller"

// data-turbo-confirm は、ブラウザの confirm ではなく画面の <dialog> で確かめる
config.forms.confirm = (message, form, submitter) =>
  confirmWithDialog(document.getElementById("admin-confirm"), message, form, submitter)

// 保存したあとの読み直し（turbo-stream の refresh）を、すぐ始める。既定では 150ms 待ち、その間に URL が変わると読み直しをやめるので、
// 一覧の続きの読み込みが重なると、保存したのに表が古いまま残る。待つのは何度も届く refresh をまとめるためで、
// ここでは保存ごとに 1 回しか届かない
session.pageRefreshDebouncePeriod = 0

const application = Application.start()
application.register("bulk-edit", BulkEditController)
application.register("checklist", ChecklistController)
application.register("circle-picker", CirclePickerController)
application.register("clipboard", ClipboardController)
application.register("confirm-submit", ConfirmSubmitController)
application.register("continuous-list", ContinuousListController)
application.register("disclosure", DisclosureController)
application.register("dropdown", DropdownController)
application.register("edit-dialog", EditDialogController)
application.register("global-search", GlobalSearchController)
application.register("link-preview", LinkPreviewController)
application.register("original-song-picker", OriginalSongPickerController)
application.register("players", PlayersController)
application.register("preference", PreferenceController)
application.register("progress-poll", ProgressPollController)
application.register("reconciliation", ReconciliationController)
application.register("reconciliation-batch", ReconciliationBatchController)
application.register("search-input", SearchInputController)
application.register("selection-dialog", SelectionDialogController)
application.register("toasts", ToastsController)
