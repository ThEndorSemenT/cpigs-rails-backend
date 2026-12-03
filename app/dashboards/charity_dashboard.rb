require "administrate/base_dashboard"

class CharityDashboard < Administrate::BaseDashboard
  ATTRIBUTE_TYPES = {
    id: Field::Number,
    name: Field::String,
    wallet_address: Field::String,
    sector: Field::String,
    description: Field::Text,
    postal_address: Field::Text,
    contact_person: Field::String,
    contact: Field::String,
    approved: Field::Boolean,
    highlighted: Field::Boolean,
    created_at: Field::DateTime,
    updated_at: Field::DateTime
  }.freeze

  COLLECTION_ATTRIBUTES = %i[name sector wallet_address approved highlighted].freeze

  SHOW_PAGE_ATTRIBUTES = %i[
    id name wallet_address sector description postal_address contact_person contact
    approved highlighted created_at updated_at
  ].freeze

  FORM_ATTRIBUTES = %i[
    name wallet_address sector description postal_address contact_person contact approved highlighted
  ].freeze

  COLLECTION_FILTERS = {
    approved: ->(resources) { resources.where(approved: true) },
    pending: ->(resources) { resources.where(approved: false) },
    highlighted: ->(resources) { resources.where(highlighted: true) }
  }.freeze

  def display_resource(charity)
    charity.name
  end
end
