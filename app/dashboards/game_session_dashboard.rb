require "administrate/base_dashboard"

# Read-only in the admin UI (see routes).
class GameSessionDashboard < Administrate::BaseDashboard
  # ATTRIBUTE_TYPES
  # a hash that describes the type of each of the model's fields.
  #
  # Each different type represents an Administrate::Field object,
  # which determines how the attribute is displayed
  # on pages throughout the dashboard.
  ATTRIBUTE_TYPES = {
    id: Field::Number,
    current_player: Field::BelongsTo,
    expires_at: Field::DateTime,
    game_result: Field::HasOne,
    game_type: Field::String,
    is_vs_cpu: Field::Boolean,
    matchmaking_token: Field::String,
    metadata: Field::String.with_options(searchable: false),
    move_deadline_at: Field::DateTime,
    moves: Field::HasMany,
    player1: Field::BelongsTo,
    player2: Field::BelongsTo,
    public_id: Field::String,
    resolved_at: Field::DateTime,
    simulation: Field::Boolean,
    status: Field::String,
    winner: Field::BelongsTo,
    created_at: Field::DateTime,
    updated_at: Field::DateTime,
  }.freeze

  # COLLECTION_ATTRIBUTES
  # an array of attributes that will be displayed on the model's index page.
  #
  # By default, it's limited to four items to reduce clutter on index pages.
  # Feel free to add, remove, or rearrange items.
  COLLECTION_ATTRIBUTES = %i[public_id game_type status player1 player2 simulation created_at].freeze

  # SHOW_PAGE_ATTRIBUTES
  # an array of attributes that will be displayed on the model's show page.
  SHOW_PAGE_ATTRIBUTES = %i[id public_id game_type status simulation is_vs_cpu player1 player2 current_player winner game_result moves expires_at move_deadline_at resolved_at metadata created_at updated_at].freeze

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

  # Overwrite this method to customize how game sessions are displayed
  # across all pages of the admin dashboard.
  #
  # def display_resource(game_session)
  #   "GameSession ##{game_session.id}"
  # end
end
