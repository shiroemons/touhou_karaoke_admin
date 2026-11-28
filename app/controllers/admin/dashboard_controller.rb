module Admin
  class DashboardController < BaseController
    layout 'admin_next'

    def show
      @home = HomeSummary.new(update_status: admin_update_status, counter: admin_metric_counter, helpers:)
      @next_action = NextActions.new(update_status: admin_update_status, counter: admin_metric_counter, helpers:).call
    end
  end
end
