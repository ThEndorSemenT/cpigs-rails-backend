namespace :cpigs do
  desc "Check on-chain config: signer address vs GAME_ADDRESS vs the contract's GameAddressUpdated events"
  task chain_check: :environment do
    chain = Blockchain::Cpigs.default
    puts "signer (wallet from credentials): #{chain.game_address}"
    puts "GAME_ADDRESS env (expected):      #{ENV['GAME_ADDRESS'].presence || '(not set)'}"

    # GameAddressUpdated(address old, address new): the last event holds the current gameAddress.
    topic  = Eth::Util.prefix_hex(Eth::Util.bin_to_hex(Eth::Util.keccak256("GameAddressUpdated(address,address)")))
    client = Eth::Client.create(ENV.fetch("ALCHEMY_POLYGON_RPC_URL"))
    logs   = client.eth_get_logs({ address: ENV["CPIGS_CONTRACT_ADDRESS"].presence || Blockchain::Cpigs::ADDRESS,
                                   topics: [topic], from_block: "earliest", to_block: "latest" })["result"]
    last   = logs.last
    if last
      current = "0x#{last['topics'][2][-40..]}"
      puts "contract gameAddress (last event): #{current}"
      puts(current.downcase == chain.game_address ? "OK: signer is the gameAddress" : "MISMATCH: gameResult will revert 'Not authorized: game'")
    else
      puts "No GameAddressUpdated events found — check the contract address / RPC provider log-range limits."
    end
  end
end
