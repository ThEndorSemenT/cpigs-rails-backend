source "https://rubygems.org"

gem "rails", "~> 8.1.3"
gem "propshaft"
gem "pg", "~> 1.1"
gem "puma", ">= 5.0"

# Background jobs
gem "sidekiq", "~> 7.0"
gem "sidekiq-cron", "~> 1.12"
# Action Cable redis adapter (config/cable.yml production); sidekiq only pulls redis-client
gem "redis", "~> 5.0"
# connection_pool 3.0 changed pop() to keyword args; sidekiq 7.x still uses positional
gem "connection_pool", "~> 2.4"

# Audit trail on Article model
gem "audited", "~> 5.0"

# Admin area (/admin): Devise for AdminUser login, Administrate for the UI
gem "devise", "~> 4.9"
gem "administrate", "~> 1.0"

# HTTP client (NewsAPI + Telegram + blockchain notifications)
gem "faraday", "~> 2.0"
gem "faraday-retry", "~> 2.0"

# Game API
gem "rack-cors"
gem "blueprinter"

# Ethereum / SIWE — wallet signature verification
gem "eth", "~> 0.5"

# Active Storage uploads, optimised with libvips before they are stored (WebImage).
gem "image_processing", "~> 1.14"
gem "ruby-vips", "~> 2.3", require: false

# AI relevance filtering
gem "ruby-openai", "~> 7.0"

gem "tzinfo-data", platforms: %i[ windows jruby ]
gem "bootsnap", require: false

group :development, :test, :production do
  gem "dotenv-rails"
end

group :development, :test do
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"
  gem "guard-rspec", require: false
  gem "rspec-rails"
  gem "factory_bot_rails"
  gem "faker"
  gem "pry-byebug"
  gem "pry-rails"
end

group :test do
  gem "database_cleaner-active_record"
end

group :development do
  gem "capistrano", require: false
  gem "capistrano3-puma", require: false
  gem "capistrano-bundler", require: false
  gem "capistrano-rails", require: false
  gem "capistrano-rbenv", require: false
  gem "web-console"
end

gem "honeybadger", "~> 6.10"
