require "administrate/base_dashboard"

class AdminUserDashboard < Administrate::BaseDashboard
  ATTRIBUTE_TYPES = {
    id: Field::Number,
    email: Field::String,
    password: Field::Password,
    password_confirmation: Field::Password,
    current_sign_in_at: Field::DateTime,
    current_sign_in_ip: Field::String,
    last_sign_in_at: Field::DateTime,
    last_sign_in_ip: Field::String,
    sign_in_count: Field::Number,
    failed_attempts: Field::Number,
    locked_at: Field::DateTime,
    created_at: Field::DateTime,
    updated_at: Field::DateTime
  }.freeze

  COLLECTION_ATTRIBUTES = %i[id email last_sign_in_at locked_at].freeze

  SHOW_PAGE_ATTRIBUTES = %i[
    id email sign_in_count current_sign_in_at current_sign_in_ip
    last_sign_in_at last_sign_in_ip failed_attempts locked_at created_at updated_at
  ].freeze

  FORM_ATTRIBUTES = %i[email password password_confirmation].freeze

  COLLECTION_FILTERS = {}.freeze

  def display_resource(admin_user)
    admin_user.email
  end
end
