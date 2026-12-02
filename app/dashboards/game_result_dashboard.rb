require "administrate/base_dashboard"

# Read-only in the admin UI (see routes).
class GameResultDashboard < Administrate::BaseDashboard
  # ATTRIBUTE_TYPES
  # a hash that describes the type of each of the model's fields.
  #
  # Each different type represents an Administrate::Field object,
  # which determines how the attribute is displayed
  # on pages throughout the dashboard.
  ATTRIBUTE_TYPES = {
    id: Field::Number,
    blockchain_notified_at: Field::DateTime,
    blockchain_raw_tx: Field::Text,
    blockchain_status: Field::String,
    blockchain_tx_data: Field::String.with_options(searchable: false),
    blockchain_tx_hash: Field::String,
    draw: Field::Boolean,
    game_session: Field::BelongsTo,
    loser: Field::BelongsTo,
    outcome_reason: Field::String,
    reveal: Field::String.with_options(searchable: false),
    token_id_lost: Field::String,
    token_id_to_add_power: Field::String,
    winner: Field::BelongsTo,
    created_at: Field::DateTime,
    updated_at: Field::DateTime,
  }.freeze

  # COLLECTION_ATTRIBUTES
  # an array of attributes that will be displayed on the model's index page.
  #
  # By default, it's limited to four items to reduce clutter on index pages.
  # Feel free to add, remove, or rearrange items.
  COLLECTION_ATTRIBUTES = %i[id game_session winner loser draw outcome_reason blockchain_status].freeze

  # SHOW_PAGE_ATTRIBUTES
  # an array of attributes that will be displayed on the model's show page.
  SHOW_PAGE_ATTRIBUTES = %i[id game_session winner loser draw outcome_reason token_id_lost token_id_to_add_power reveal blockchain_status blockchain_tx_hash blockchain_notified_at blockchain_tx_data created_at].freeze

  # FORM_ATTRIBUTES
  # an array of attributes that will be displayed
  # on the model's form (`new` and `edit`) pages.
  FORM_ATTRIBUTES = %i[].freeze

  # COLLECTION_FILTERS
  # a hash that defines filters that can be used while searching via the search
  # field of the dashboard.
  #
  # For example to add an option to search for open resources by typing "open:"
  # in the search field:
  #
  #   COLLECTION_FILTERS = {
  #     open: ->(resources) { resources.where(open: true) }
  #   }.freeze
  COLLECTION_FILTERS = {}.freeze

  # Overwrite this method to customize how game results are displayed
  # across all pages of the admin dashboard.
  #
  # def display_resource(game_result)
  #   "GameResult ##{game_result.id}"
  # end
end
