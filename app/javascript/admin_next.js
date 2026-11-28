// 新しい外枠（admin_next）の入口。Turbo と Stimulus だけを読み込み、rails-ujs は読み込まない
// （両方を読むと確認ダイアログが二重に出るか、片方が効かなくなるため）
import { config } from "@hotwired/turbo"
import { Application } from "@hotwired/stimulus"
import { confirmWithDialog } from "./admin_next/lib/confirm"
import BulkEditController from "./admin_next/controllers/bulk_edit_controller"
import DisclosureController from "./admin_next/controllers/disclosure_controller"
import DropdownController from "./admin_next/controllers/dropdown_controller"
import GlobalSearchController from "./admin_next/controllers/global_search_controller"
import ProgressPollController from "./admin_next/controllers/progress_poll_controller"
import SearchInputController from "./admin_next/controllers/search_input_controller"

// data-turbo-confirm は、ブラウザの confirm ではなく画面の <dialog> で確かめる
config.forms.confirm = (message, form, submitter) =>
  confirmWithDialog(document.getElementById("admin-confirm"), message, form, submitter)

const application = Application.start()
application.register("bulk-edit", BulkEditController)
application.register("disclosure", DisclosureController)
application.register("dropdown", DropdownController)
application.register("global-search", GlobalSearchController)
application.register("progress-poll", ProgressPollController)
application.register("search-input", SearchInputController)
