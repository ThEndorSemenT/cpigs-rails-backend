require "administrate/base_dashboard"

class SimulatedNftDashboard < Administrate::BaseDashboard
  ATTRIBUTE_TYPES = {
    id: Field::Number,
    wallet_address: Field::String,
    collection: Field::String,
    token_id: Field::String,
    name: Field::String,
    image_url: Field::String,
    burn_power: Field::Number,
    status: Field::Select.with_options(collection: SimulatedNft::STATUSES),
    metadata: Field::String.with_options(searchable: false),
    created_at: Field::DateTime,
    updated_at: Field::DateTime
  }.freeze

  COLLECTION_ATTRIBUTES = %i[wallet_address collection token_id name burn_power status].freeze

  SHOW_PAGE_ATTRIBUTES = %i[
    id wallet_address collection token_id name image_url burn_power status metadata created_at updated_at
  ].freeze

  FORM_ATTRIBUTES = %i[wallet_address collection token_id name image_url burn_power status].freeze

  COLLECTION_FILTERS = {
    available: ->(resources) { resources.where(status: "available") },
    locked: ->(resources) { resources.where(status: "locked") },
    lost: ->(resources) { resources.where(status: "lost") }
  }.freeze

  def display_resource(nft)
    "#{nft.collection}##{nft.token_id} (#{nft.name})"
  end
end
