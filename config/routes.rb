Rails.application.routes.draw do
  require "sidekiq/web"
  require "sidekiq/cron/web"

  # Back-office login (email + password). No registration: see `rake admin:create`.
  devise_for :admin_users, path: "admin", skip: :registrations,
             path_names: { sign_in: "login", sign_out: "logout" }

  authenticate :admin_user do
    mount Sidekiq::Web, at: "/sk"
  end

  # Back-office UI (Administrate). Game data is read-only; simulated NFTs and
  # admin users are editable.
  namespace :admin do
    resources :players,       only: %i[index show]
    resources :game_sessions, only: %i[index show]
    resources :game_results,  only: %i[index show]
    resources :moves,         only: %i[index show]
    resources :simulated_nfts
    resources :charities
    resources :good_deeds
    resources :admin_users
    resource  :simulation_cards, path: "simulation-cards", only: %i[show create destroy]

    root to: "simulated_nfts#index"
  end

  # Active Storage ships an upload endpoint without authentication. Nothing uses it
  # (uploads go through the admin forms), so close it.
  post "/rails/active_storage/direct_uploads", to: proc { [404, {}, []] }

  # Action Cable WebSocket endpoint
  mount ActionCable.server => "/cable"

  # Health check
  get "/up", to: proc { [200, {}, ["OK"]] }

  # Game API
  namespace :api do
    namespace :v1 do
      get  "health",                               to: "health#show"
      post "auth/verify",                          to: "auth/sessions#verify"
      post "auth/simulate",                        to: "auth/simulations#create"
      get  "players/:wallet_address/nonce",        to: "players#nonce"
      get  "players/:wallet_address/cards",        to: "player_cards#index"
      get  "players/:wallet_address",              to: "players#show"
      get  "charities",                            to: "charities#index"
      get  "good_deeds",                           to: "good_deeds#index"
      post "matchmaking",                          to: "matchmaking#create"
      resources :game_sessions, only: %i[show] do
        post "moves", to: "game_sessions#submit_move", on: :member
      end
      post 'rpc/polygon', to: 'rpc#polygon'
    end
  end

  # Article preview pages — the short-URL destination
  # Constraint ensures this never swallows /rails/... or /up
  get "/:public_id", to: "articles#show", as: :article,
    constraints: { public_id: /[a-z0-9]{8}/ }

  # Root redirects to the main corruptedpigs site
  root to: redirect("https://corruptedpigs.com", status: 302)
end
