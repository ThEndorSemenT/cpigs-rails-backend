require "rails_helper"

RSpec.describe "GET /api/v1/good_deeds", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  def deeds
    JSON.parse(response.body)["good_deeds"]
  end

  it "lists published deeds up to today in Lisbon, oldest first" do
    create(:good_deed, date: "2026-07-02")
    create(:good_deed, date: "2026-07-01")
    create(:good_deed, date: "2026-06-30", published: false)
    create(:good_deed, date: "2026-07-03")

    # 23:30 UTC on the 1st is already the 2nd in Lisbon (summer time).
    travel_to(Time.utc(2026, 7, 1, 23, 30)) { get "/api/v1/good_deeds" }

    expect(deeds.map { |d| d["date"] }).to eq(%w[2026-07-01 2026-07-02])
  end

  it "returns the text in the requested language, Portuguese by default" do
    create(:good_deed, text_pt: "Olá", text_en: "Hello")

    { nil => "Olá", "pt" => "Olá", "en" => "Hello", "fr" => "Olá" }.each do |lang, text|
      get "/api/v1/good_deeds", params: { lang: lang }.compact
      expect(deeds.first["text"]).to eq(text), "lang=#{lang.inspect}"
    end
    expect(deeds.first.keys).to match_array(%w[date text post_url image_url])
  end

  it "falls back to the other language and serves a cacheable picture" do
    create(:good_deed, text_pt: "Olá", post_url: "https://x.com/CorruptedPigs/status/1")

    get "/api/v1/good_deeds", params: { lang: "en" }
    deed = deeds.first
    expect(deed).to include("text" => "Olá", "post_url" => "https://x.com/CorruptedPigs/status/1")

    # Cloudflare only caches public responses that set no cookie.
    get URI(deed["image_url"]).path
    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq("image/webp")
    expect(response.headers["Cache-Control"]).to include("public")
    expect(response.headers["Set-Cookie"]).to be_nil
    expect(deed["image_url"]).to end_with(".webp")
  end

  it "has no open upload endpoint" do
    post "/rails/active_storage/direct_uploads",
         params: { blob: { filename: "a.txt", byte_size: 1, checksum: "x", content_type: "text/plain" } }

    expect(response).to have_http_status(:not_found)
    expect(ActiveStorage::Blob.count).to eq(0)
  end
end
