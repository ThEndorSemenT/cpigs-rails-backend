require "rails_helper"

RSpec.describe "Admin good deeds", type: :request do
  before { sign_in create(:admin_user) }

  let(:upload) { fixture_file_upload("deed.jpg", "image/jpeg") }

  it "uploads a deed, then edits it without choosing the picture again" do
    get "/admin/good_deeds/new"
    expect(response.body).to include('enctype="multipart/form-data"', 'type="file"')

    post "/admin/good_deeds", params: { good_deed: { date: "2026-05-01", text_pt: "Olá", photo: upload } }
    deed = GoodDeed.find_by!(date: "2026-05-01")
    expect(deed.photo.filename.to_s).to eq("deed.webp")

    patch "/admin/good_deeds/#{deed.id}", params: { good_deed: { text_en: "Hello" } }
    expect(deed.reload.text_en).to eq("Hello")
    expect(deed.photo).to be_attached

    ["/admin/good_deeds", "/admin/good_deeds/#{deed.id}", "/admin/good_deeds/#{deed.id}/edit"].each do |path|
      get path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("deed.webp")
    end
  end

  it "shows the error for a file that is not a picture" do
    bad = fixture_file_upload(Rails.root.join("Gemfile"), "image/jpeg")

    post "/admin/good_deeds", params: { good_deed: { date: "2026-05-01", text_pt: "Olá", photo: bad } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("must be a JPEG, PNG or WebP picture")
    expect(GoodDeed.count).to eq(0)
  end
end
