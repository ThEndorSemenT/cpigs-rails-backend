require "administrate/base_dashboard"

# Read-only: players are created by the wallet login flow.
class PlayerDashboard < Administrate::BaseDashboard
  ATTRIBUTE_TYPES = {
    id: Field::Number,
    wallet_address: Field::String,
    created_at: Field::DateTime,
    updated_at: Field::DateTime
  }.freeze

  COLLECTION_ATTRIBUTES = %i[id wallet_address created_at].freeze
  SHOW_PAGE_ATTRIBUTES  = %i[id wallet_address created_at updated_at].freeze
  FORM_ATTRIBUTES       = %i[].freeze
  COLLECTION_FILTERS    = {}.freeze

  def display_resource(player)
    player.wallet_address
  end
end
