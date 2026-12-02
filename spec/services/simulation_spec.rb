require "rails_helper"

RSpec.describe Simulation do
  it ".allowed? follows config (true by default in test)" do
    expect(described_class.allowed?).to be(true)
  end

  it ".allowed? is false when not allowed", :simulation_not_allowed do
    expect(described_class.allowed?).to be(false)
  end

  describe ".ensure_tooling_allowed!" do
    it "passes outside production" do
      expect { described_class.ensure_tooling_allowed! }.not_to raise_error
    end

    it "blocks in production when simulation is not allowed", :simulation_not_allowed do
      allow(Rails.env).to receive(:production?).and_return(true)
      expect { described_class.ensure_tooling_allowed! }.to raise_error(Simulation::BlockedError, /production/)
    end

    it "passes in production when simulation is allowed" do
      allow(Rails.env).to receive(:production?).and_return(true)
      expect { described_class.ensure_tooling_allowed! }.not_to raise_error
    end
  end

  it ".normalize_wallet! downcases valid wallets and rejects invalid ones" do
    expect(described_class.normalize_wallet!("0x#{'AB' * 20}")).to eq("0x#{'ab' * 20}")
    expect { described_class.normalize_wallet!("nope") }.to raise_error(ArgumentError)
  end

  it ".signal? only accepts `on` (case-insensitive)" do
    expect(described_class.signal?("on")).to be(true)
    expect(described_class.signal?(" ON ")).to be(true)
    [nil, "", "off", "true", "1"].each { |v| expect(described_class.signal?(v)).to be(false) }
  end
end
