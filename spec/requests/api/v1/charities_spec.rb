require "rails_helper"

RSpec.describe "GET /api/v1/charities", type: :request do
  it "lists only approved charities, highlighted first, without private fields" do
    create(:charity, name: "B", contact: "secret@x.org", contact_person: "Ana")
    create(:charity, name: "Z", highlighted: true)
    create(:charity, name: "Hidden", approved: false)

    get "/api/v1/charities"

    body = JSON.parse(response.body)
    expect(response).to have_http_status(:ok)
    expect(body["charities"].map { |c| c["name"] }).to eq(%w[Z B])
    expect(body["charities"].first.keys).to match_array(
      %w[id name sector description address wallet_address highlighted]
    )
    expect(response.body).not_to include("secret@x.org")
  end

  it "flags the data as specimen only where simulation is allowed" do
    allow(Simulation).to receive(:allowed?).and_return(false)
    get "/api/v1/charities"
    expect(JSON.parse(response.body)).to include("specimen" => false)

    allow(Simulation).to receive(:allowed?).and_return(true)
    get "/api/v1/charities"
    expect(JSON.parse(response.body)).to include("specimen" => true)
  end
end
