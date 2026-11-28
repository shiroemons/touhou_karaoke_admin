// 新しい外枠（admin_next）の入口。Turbo と Stimulus だけを読み込み、rails-ujs は読み込まない
// （両方を読むと確認ダイアログが二重に出るか、片方が効かなくなるため）
import "@hotwired/turbo"
import { Application } from "@hotwired/stimulus"
import DisclosureController from "./admin_next/controllers/disclosure_controller"
import GlobalSearchController from "./admin_next/controllers/global_search_controller"

const application = Application.start()
application.register("disclosure", DisclosureController)
application.register("global-search", GlobalSearchController)
