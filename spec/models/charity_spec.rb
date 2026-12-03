require "rails_helper"

RSpec.describe Charity do
  it "normalizes and validates the wallet" do
    c = create(:charity, wallet_address: "0x#{'AB' * 20}")
    expect(c.wallet_address).to eq("0x#{'ab' * 20}")
    expect(build(:charity, wallet_address: "nope")).not_to be_valid
    expect(build(:charity, wallet_address: c.wallet_address)).not_to be_valid
  end
end
