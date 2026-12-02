require "rails_helper"

RSpec.describe "Admin authentication", type: :request do
  it "redirects signed-out visitors to the login page" do
    %w[/admin /admin/players /admin/simulation-cards /admin/admin_users].each do |path|
      get path
      expect(response).to redirect_to("/admin/login"), path
    end
  end

  it "protects Sidekiq Web" do
    get "/sk"
    expect(response).to have_http_status(:not_found).or redirect_to("/admin/login")
  end

  it "serves Sidekiq Web to a signed-in admin" do
    sign_in create(:admin_user)
    get "/sk"
    expect(response).to have_http_status(:ok)
  end

  it "signs in with email and password" do
    admin = create(:admin_user)
    post "/admin/login", params: { admin_user: { email: admin.email, password: admin.password } }
    expect(response).to redirect_to("/admin")
    follow_redirect!
    expect(response).to have_http_status(:ok)
  end

  it "rejects a wrong password" do
    admin = create(:admin_user)
    post "/admin/login", params: { admin_user: { email: admin.email, password: "wrong-password-123" } }
    expect(response).not_to redirect_to("/admin")
  end
end
