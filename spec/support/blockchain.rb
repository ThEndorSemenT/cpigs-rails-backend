# In-memory stand-in for Blockchain::Cpigs. Installed for every example (no network, ever);
# use `fake_chain` to arrange ownership / consent / failures.
class FakeChain
  attr_reader :sent, :built
  attr_accessor :consent_default, :build_error, :broadcast_error, :receipt_result, :game_wallet_error, :rpc_down

  def initialize
    @owners = {}
    @burn   = {}
    @consent = {}
    @consent_default = true
    @sent  = []
    @built = []
    @receipt_result = { success: true, block: 123 }
  end

  def give(wallet, token_id, burn_power: 1)
    @owners[token_id.to_s] = wallet.downcase
    @burn[token_id.to_s]   = burn_power
  end

  def set_consent(wallet, value) = @consent[wallet.downcase] = value

  def consent?(wallet)
    raise Blockchain::Cpigs::Error, "rpc down" if rpc_down
    @consent.fetch(wallet.downcase, consent_default)
  end

  def owner_of(token_id)
    raise Blockchain::Cpigs::Error, "rpc down" if rpc_down
    @owners[token_id.to_s]
  end

  def burn_power(token_id) = @burn.fetch(token_id.to_s)

  def ensure_game_wallet!
    raise game_wallet_error if game_wallet_error
  end

  def build_game_result_tx(**args)
    raise build_error if build_error
    @built << args
    { tx_hash: "0x#{'ab' * 32}", raw_tx: "0x02f8" }
  end

  def broadcast(raw_tx)
    raise broadcast_error if broadcast_error
    @sent << raw_tx
  end

  def receipt(_tx_hash) = receipt_result
end

module BlockchainHelpers
  def fake_chain = @fake_chain ||= FakeChain.new
end

RSpec.configure do |config|
  config.include BlockchainHelpers
  config.before(:each) { ActiveJob::Base.queue_adapter.enqueued_jobs.clear }
  config.before(:each) { allow(Blockchain::Cpigs).to receive(:default).and_return(fake_chain) }
end
