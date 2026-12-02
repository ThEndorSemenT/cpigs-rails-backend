module Admin
  # Base for all back-office controllers (Administrate + custom pages).
  class ApplicationController < Administrate::ApplicationController
    before_action :authenticate_admin_user!

    private

    # Administrate asks for this to scope e.g. audit trails; also used for logging.
    def current_admin
      current_admin_user
    end
  end
end
