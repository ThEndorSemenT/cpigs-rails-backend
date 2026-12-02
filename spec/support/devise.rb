RSpec.configure do |config|
  config.include Devise::Test::IntegrationHelpers, type: :request

  # Devise registers its mappings while routes are drawn, which is lazy in test.
  config.before(:suite) { Rails.application.routes_reloader.execute_unless_loaded }
end
