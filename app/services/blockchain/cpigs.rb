# Thin client for the CPigs ERC-721 contract on Polygon (see docs/game-result-contract.md).
#
# Reads (ownerOf / getBurnPower / hasValidGameConsent) need only the RPC URL.
# Writes (gameResult) are signed locally with the `gameAddress` wallet key and the
# signed tx is returned to the caller UNBROADCAST, so it can be persisted before
# sending (idempotent retries) — see Blockchain::NotifyResultJob.
#
# Never call this for simulated sessions: callers run Simulation::Guard first.
module Blockchain
  class Cpigs
    class Error         < StandardError; end
    # Missing/inconsistent configuration. Permanent until an operator fixes it.
    class NotConfigured < Error; end
    # The contract rejects the call (no consent, loser lost the card, not gameAddress…).
    # Permanent: retrying the same call will revert again.
    class Reverted      < Error; end

    ADDRESS = "0xc03B2ed81Cfce282D5cd921D429262f7cca3651f".freeze # Polygon mainnet
    CHAIN_ID = 137
    MIN_PRIORITY_FEE = 30_000_000_000 # Polygon enforces a 25 gwei tip floor
    GAS_BUFFER = 1.3

    def self.default
      new
    end

    # `client:` / `key:` are injectable for specs.
    def initialize(client: nil, key: nil, address: nil, rpc_url: nil)
      @client  = client
      @key     = key
      @address = address || ENV["CPIGS_CONTRACT_ADDRESS"].presence || ADDRESS
      @rpc_url = rpc_url
    end

    # --- reads ---------------------------------------------------------------

    # Lower-cased owner address, or nil if the token does not exist.
    def owner_of(token_id)
      call("ownerOf", uint(token_id))&.to_s&.downcase
    rescue Reverted
      nil
    end

    def burn_power(token_id)
      Integer(call("getBurnPower", uint(token_id)))
    end

    def consent?(wallet)
      call("hasValidGameConsent", wallet.to_s) == true
    end

    # --- writes --------------------------------------------------------------

    # Address derived from the configured key — must equal the contract's `gameAddress`.
    def game_address
      signer.address.to_s.downcase
    end

    # Fails fast on a configuration mismatch (GAME_ADDRESS = the address read from the
    # contract's GameAddressUpdated events, see `rake cpigs:chain_check`).
    def ensure_game_wallet!
      expected = ENV["GAME_ADDRESS"].presence&.downcase
      if expected.nil?
        raise NotConfigured, "GAME_ADDRESS is not set (expected gameAddress of the contract)"
      end
      return if expected == game_address

      raise NotConfigured, "Signer #{game_address} is not the contract gameAddress #{expected}"
    end

    # Builds + signs `gameResult(...)` and dry-runs it (eth_estimateGas) so reverts are
    # detected before any gas is spent. Returns { tx_hash:, raw_tx: } — NOT broadcast.
    def build_game_result_tx(loser:, winner:, card_a:, card_b:, lost:, power:)
      args  = [loser.to_s, winner.to_s, uint(card_a), uint(card_b), uint(lost), uint(power)]
      fun   = contract.functions.find { |f| f.name == "gameResult" }
      data  = Eth::Util.prefix_hex(fun.signature + Eth::Util.bin_to_hex(Eth::Abi.encode(fun.inputs.map(&:parsed_type), args)))
      from  = signer.address.to_s

      gas = estimate_gas(from: from, to: contract.address, data: data)
      priority, max_fee = fees
      tx = Eth::Tx.new(
        chain_id: CHAIN_ID, nonce: client.get_nonce(from), priority_fee: priority, max_gas_fee: max_fee,
        gas_limit: (gas * GAS_BUFFER).ceil, to: contract.address, value: 0, data: data, from: from
      )
      tx.sign(signer)
      { tx_hash: Eth::Util.prefix_hex(tx.hash), raw_tx: tx.hex }
    end

    # Re-broadcasting an already-known tx is fine ("already known" / "nonce too low" with
    # a mined receipt is resolved by the caller via #receipt).
    def broadcast(raw_tx)
      client.eth_send_raw_transaction(raw_tx)["result"]
    rescue IOError => e
      return if e.message.match?(/already known|known transaction|nonce too low/i)

      raise Error, e.message
    end

    # nil while pending; { success:, block: } once mined.
    def receipt(tx_hash)
      r = client.eth_get_transaction_receipt(tx_hash)["result"]
      return nil if r.nil?

      { success: r["status"] == "0x1", block: r["blockNumber"].to_i(16) }
    rescue IOError => e
      raise Error, e.message
    end

    private

    def call(name, *args)
      client.call(contract, name, *args)
    rescue IOError, Eth::Client::ContractExecutionError => e
      raise(revert?(e) ? Reverted : Error, e.message)
    rescue Errno::ECONNREFUSED, Net::OpenTimeout, Net::ReadTimeout, SocketError, JSON::ParserError => e
      raise Error, "RPC unavailable: #{e.class}: #{e.message}"
    end

    def estimate_gas(params)
      Integer(client.eth_estimate_gas(params)["result"], 16)
    rescue IOError => e
      raise(revert?(e) ? Reverted : Error, e.message)
    end

    def revert?(error)
      error.message.match?(/revert|Not authorized|ERC721|consent/i)
    end

    def fees
      tip = [client.eth_max_priority_fee_per_gas["result"].to_i(16), MIN_PRIORITY_FEE].max
      gas_price = client.eth_gas_price["result"].to_i(16)
      [tip, [gas_price * 2, tip * 2].max]
    rescue IOError => e
      raise Error, e.message
    end

    def uint(value)
      Integer(value.to_s, 10)
    rescue ArgumentError
      raise Error, "Invalid token id: #{value.inspect}"
    end

    def client
      @client ||= begin
        url = @rpc_url || ENV["ALCHEMY_POLYGON_RPC_URL"].presence
        raise NotConfigured, "ALCHEMY_POLYGON_RPC_URL is not set" unless url

        Eth::Client.create(url)
      end
    end

    def signer
      @key ||= begin
        priv = Rails.application.credentials.dig(:game, :wallet_private_key).presence ||
               ENV["GAME_WALLET_PRIVATE_KEY"].presence
        raise NotConfigured, "game wallet key missing (credentials game.wallet_private_key)" unless priv

        Eth::Key.new(priv: priv.delete_prefix("0x"))
      end
    end

    def contract
      @contract ||= Eth::Contract.from_abi(name: "CPigs", address: @address, abi: abi)
    end

    def fn(name, inputs, outputs = [], mutability = "view")
      {
        "type" => "function", "name" => name, "stateMutability" => mutability,
        "inputs"  => inputs.each_with_index.map { |t, i| { "name" => "a#{i}", "type" => t } },
        "outputs" => outputs.map { |t| { "name" => "", "type" => t } }
      }
    end

    def abi
      [
        fn("ownerOf", %w[uint256], %w[address]),
        fn("getBurnPower", %w[uint256], %w[uint256]),
        fn("hasValidGameConsent", %w[address], %w[bool]),
        fn("gameResult", %w[address address uint256 uint256 uint256 uint256], [], "nonpayable")
      ]
    end
  end
end
