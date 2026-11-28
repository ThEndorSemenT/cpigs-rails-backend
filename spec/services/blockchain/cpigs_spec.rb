require "rails_helper"

# Exercises the REAL client against a stubbed JSON-RPC layer (no network).
RSpec.describe Blockchain::Cpigs do
  # Each example talks to the real class, not the global FakeChain.
  before { allow(Blockchain::Cpigs).to receive(:default).and_call_original }

  let(:key) { Eth::Key.new }
  let(:rpc) do
    Class.new do
      attr_reader :calls
      attr_accessor :estimate_error

      def initialize = (@calls = []; @answers = {})
      def stub(method, result) = @answers[method] = result

      %i[eth_estimate_gas eth_max_priority_fee_per_gas eth_gas_price eth_send_raw_transaction eth_get_transaction_receipt eth_call].each do |m|
        define_method(m) do |*args|
          @calls << [m, args]
          raise IOError, estimate_error if m == :eth_estimate_gas && estimate_error
          { "result" => @answers.fetch(m) }
        end
      end

      def get_nonce(_addr) = 7
      def call(contract, name, *args) = @answers.fetch(:"call_#{name}").call(*args)
    end.new
  end
  let(:chain) { described_class.new(client: rpc, key: key) }
  let(:loser)  { "0x#{'11' * 20}" }
  let(:winner) { "0x#{'22' * 20}" }

  before do
    rpc.stub(:eth_estimate_gas, "0x30d40")        # 200000
    rpc.stub(:eth_max_priority_fee_per_gas, "0x1")
    rpc.stub(:eth_gas_price, "0x6fc23ac00")       # 30 gwei
    rpc.stub(:eth_send_raw_transaction, "0xhash")
  end

  describe "#build_game_result_tx" do
    def build = chain.build_game_result_tx(loser: loser, winner: winner, card_a: "11", card_b: "21", lost: "21", power: "11")

    it "signs an EIP-1559 gameResult tx to the CPigs contract from the configured wallet, without broadcasting" do
      built = build
      tx = Eth::Tx.decode(built[:raw_tx])
      expect(tx.signer_nonce).to eq(7)
      expect(Eth::Util.prefix_hex(tx.destination.to_s).downcase).to eq(Blockchain::Cpigs::ADDRESS.downcase)
      expect(tx.chain_id).to eq(137)
      expect(Eth::Util.prefix_hex(tx.sender.to_s).downcase).to eq(key.address.to_s.downcase) # recovered from the signature
      expect(tx.signer_nonce).to eq(7)
      expect(tx.gas_limit).to eq((200_000 * 1.3).ceil)
      expect(tx.max_priority_fee_per_gas).to be >= Blockchain::Cpigs::MIN_PRIORITY_FEE
      expect(built[:tx_hash]).to match(/\A0x\h{64}\z/)
      expect(rpc.calls.map(&:first)).not_to include(:eth_send_raw_transaction)
    end

    it "encodes the gameResult(loser, winner, cardA, cardB, lost, power) calldata" do
      tx = Eth::Tx.decode(build[:raw_tx])
      sig = Eth::Util.bin_to_hex(Eth::Util.keccak256("gameResult(address,address,uint256,uint256,uint256,uint256)"))[0, 8]
      expect(tx.payload.unpack1("H*")).to start_with(sig)
      args = tx.payload.unpack1("H*")[8..].scan(/.{64}/)
      expect(args.map { |a| a.to_i(16) }).to eq([loser.to_i(16), winner.to_i(16), 11, 21, 21, 11])
    end

    it "raises Reverted when the dry-run reverts (e.g. missing consent), before any gas is spent" do
      rpc.estimate_error = "execution reverted: Consent required"
      expect { build }.to raise_error(described_class::Reverted)
    end

    it "treats other RPC errors as transient" do
      rpc.estimate_error = "rate limited"
      expect { build }.to raise_error(described_class::Error) { |e| expect(e).not_to be_a(described_class::Reverted) }
    end

    it "rejects non-numeric token ids" do
      expect { chain.build_game_result_tx(loser: loser, winner: winner, card_a: "x", card_b: "1", lost: "1", power: "1") }
        .to raise_error(described_class::Error, /Invalid token id/)
    end
  end

  describe "#ensure_game_wallet!" do
    it "requires GAME_ADDRESS and a matching signer" do
      stub_const("ENV", ENV.to_hash.merge("GAME_ADDRESS" => nil))
      expect { chain.ensure_game_wallet! }.to raise_error(described_class::NotConfigured, /GAME_ADDRESS is not set/)

      stub_const("ENV", ENV.to_hash.merge("GAME_ADDRESS" => "0x#{'99' * 20}"))
      expect { chain.ensure_game_wallet! }.to raise_error(described_class::NotConfigured, /not the contract gameAddress/)

      stub_const("ENV", ENV.to_hash.merge("GAME_ADDRESS" => key.address.to_s.upcase.sub("0X", "0x")))
      expect { chain.ensure_game_wallet! }.not_to raise_error
    end
  end

  describe "#broadcast / #receipt" do
    it "treats an already-known tx as success (idempotent re-broadcast)" do
      allow(rpc).to receive(:eth_send_raw_transaction).and_raise(IOError, "already known")
      expect { chain.broadcast("0x02") }.not_to raise_error
    end

    it "returns nil while pending and the status once mined" do
      rpc.stub(:eth_get_transaction_receipt, nil)
      expect(chain.receipt("0xh")).to be_nil
      rpc.stub(:eth_get_transaction_receipt, { "status" => "0x1", "blockNumber" => "0x10" })
      expect(chain.receipt("0xh")).to eq(success: true, block: 16)
      rpc.stub(:eth_get_transaction_receipt, { "status" => "0x0", "blockNumber" => "0x10" })
      expect(chain.receipt("0xh")).to eq(success: false, block: 16)
    end
  end

  describe "reads" do
    it "maps ownerOf/getBurnPower/hasValidGameConsent" do
      rpc.stub(:call_ownerOf, ->(id) { id == 1 ? "0xABCDEF0000000000000000000000000000000001" : (raise IOError, "execution reverted: ERC721: invalid token ID") })
      rpc.stub(:call_getBurnPower, ->(_id) { 9 })
      rpc.stub(:call_hasValidGameConsent, ->(_w) { true })
      expect(chain.owner_of("1")).to eq("0xabcdef0000000000000000000000000000000001")
      expect(chain.owner_of("2")).to be_nil # nonexistent token reverts
      expect(chain.burn_power("1")).to eq(9)
      expect(chain.consent?(loser)).to be(true)
    end

    it "raises NotConfigured without an RPC URL" do
      stub_const("ENV", ENV.to_hash.merge("ALCHEMY_POLYGON_RPC_URL" => nil))
      expect { described_class.new.owner_of("1") }.to raise_error(described_class::NotConfigured, /RPC_URL/)
    end
  end
end
