# Settles a finished game on-chain: signs and sends
#   gameResult(loser, winner, tokenIdCardA, tokenIdCardB, tokenIdLost, tokenIdToAddPower)
# from the `gameAddress` wallet (key: credentials game.wallet_private_key — see Blockchain::Cpigs
# and docs/game-result-contract.md).
#
# Idempotency / retries
#   * The signed tx (hash + raw) is persisted BEFORE it is broadcast; a retry re-broadcasts that
#     same tx and never builds a second one. Sends are serialised with a PG advisory lock (nonce).
#   * Transient failures (RPC down) raise Blockchain::Cpigs::Error → retried 5× with back-off,
#     then the result is marked `failed`.
#   * Permanent failures (contract revert: consent missing / loser no longer owns the card / not
#     gameAddress; wallet misconfigured) mark `failed` immediately — no retry would help.
#   * The receipt is polled by re-enqueueing (no worker is blocked waiting for a block).
#   * Draws, simulation and nil winner/loser are NEVER submitted (`skipped`).
#   * Missing token_id_lost / token_id_to_add_power (OPEN product item) → `awaiting_stakes`.
#
# `failed` results are not retried automatically. To retry by hand after fixing the cause:
#   (GameResult or GameRound).find(id).update!(blockchain_status: "pending", blockchain_tx_hash: nil, blockchain_raw_tx: nil)
#   Blockchain::NotifyResultJob.perform_later(id)   # GameRound: perform_later(id, 0, "GameRound")
module Blockchain
  class NotifyResultJob < ApplicationJob
    queue_as :blockchain

    SEND_LOCK_KEY      = 7_340_001 # pg_advisory_xact_lock: one tx build+send at a time (nonce)
    POLL_INTERVAL      = 15.seconds
    MAX_RECEIPT_POLLS  = 40 # ≈ 10 minutes

    # Records that can be settled; the third job argument names the class (default GameResult).
    SETTLEABLE = { "GameResult" => GameResult, "GameRound" => GameRound }.freeze

    retry_on Blockchain::Cpigs::Error, wait: :polynomially_longer, attempts: 5 do |job, error|
      result = SETTLEABLE.fetch(job.arguments[2] || "GameResult").find_by(id: job.arguments.first)
      job.class.fail_result(result, error) if result && !%w[notified skipped].include?(result.blockchain_status)
    end

    def self.fail_result(result, error)
      result.mark_failed!(error: error.message, class: error.class.name)
      Honeybadger.notify(error, context: { game_result_id: result.id }) if defined?(Honeybadger)
      Games::Events.blockchain_status(result)
    end

    def perform(game_result_id, polls = 0, kind = "GameResult")
      result = SETTLEABLE.fetch(kind).includes(:winner, :loser, :game_session).find_by(id: game_result_id)
      return unless result
      return unless %w[pending submitted].include?(result.blockchain_status)
      return if skip_unless_eligible!(result)
      return if await_stakes!(result)

      Simulation::Guard.ensure_chain_allowed!(result.game_session)
      chain = Blockchain::Cpigs.default
      submit!(result, chain) if result.blockchain_tx_hash.blank?
      settle!(result, chain, polls)
    rescue Blockchain::Cpigs::Reverted, Blockchain::Cpigs::NotConfigured => e
      self.class.fail_result(result, e)
    end

    private

    # Defence in depth — ResolveSession already decides this. Returns true when it skipped.
    def skip_unless_eligible!(result)
      return false if result.chain_eligible?

      result.skip_blockchain!
      Games::Events.blockchain_status(result)
      true
    end

    def await_stakes!(result)
      return false if result.token_id_lost.present? && result.token_id_to_add_power.present?

      result.update!(blockchain_status: "awaiting_stakes")
      Games::Events.blockchain_status(result)
      true
    end

    def submit!(result, chain)
      GameResult.transaction do
        GameResult.connection.execute("SELECT pg_advisory_xact_lock(#{SEND_LOCK_KEY})")
        result.lock!
        next if result.blockchain_tx_hash.present? # another worker got here first

        chain.ensure_game_wallet!
        built = chain.build_game_result_tx(
          loser:  result.loser.wallet_address,   winner: result.winner.wallet_address,
          # CardA/CardB are only emitted by the contract (never checked): winner's power card / loser's lost card.
          card_a: result.token_id_to_add_power,  card_b: result.token_id_lost,
          lost:   result.token_id_lost,          power:  result.token_id_to_add_power
        )
        result.mark_submitted!(tx_hash: built[:tx_hash], raw_tx: built[:raw_tx])
        broadcast(chain, result) # inside the lock so the next worker sees our pending nonce
      end
      Games::Events.blockchain_status(result)
    end

    # A failed broadcast here is not fatal: the tx is persisted and re-broadcast on the next poll.
    def broadcast(chain, result)
      chain.broadcast(result.blockchain_raw_tx)
    rescue Blockchain::Cpigs::Error => e
      Rails.logger.warn("[Blockchain::NotifyResultJob] broadcast of #{result.blockchain_tx_hash} failed: #{e.message}")
    end

    def settle!(result, chain, polls)
      receipt = chain.receipt(result.blockchain_tx_hash)

      if receipt.nil?
        if polls >= MAX_RECEIPT_POLLS
          self.class.fail_result(result, Blockchain::Cpigs::Error.new("No receipt for #{result.blockchain_tx_hash} after #{polls} polls"))
        else
          broadcast(chain, result) if polls.positive? && (polls == 1 || (polls % 4).zero?) # nudge a possibly dropped tx
          args = [result.id, polls + 1]
          args << result.class.name unless result.instance_of?(GameResult)
          self.class.set(wait: POLL_INTERVAL).perform_later(*args)
        end
      elsif receipt[:success]
        result.mark_notified!(block: receipt[:block])
        Games::Events.blockchain_status(result)
      else
        self.class.fail_result(result, Blockchain::Cpigs::Reverted.new("Transaction #{result.blockchain_tx_hash} reverted on-chain (block #{receipt[:block]})"))
      end
    end
  end
end
