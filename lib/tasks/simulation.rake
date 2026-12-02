namespace :simulation do
  # Runs the block, turning expected service errors into a clean `abort`.
  def simulation_run
    Simulation.ensure_tooling_allowed!
    yield
  rescue Simulation::BlockedError, Simulation::Catalog::UnknownCollection, ArgumentError => e
    abort e.message
  end

  desc "Assign random simulated NFTs: simulation:assign[wallet,count,collection]"
  task :assign, %i[wallet count collection] => :environment do |_t, args|
    simulation_run do
      wallet     = Simulation.normalize_wallet!(args[:wallet])
      count      = Integer(args[:count] || 0, exception: false)
      abort "count must be a positive integer" unless count&.positive?
      collection = args[:collection].presence || Simulation.collection

      result = Simulation::AssignCards.call(wallet: wallet, count: count, collection: collection)
      puts "Assigned #{result.assigned.size}/#{result.requested} new cards to #{wallet} " \
           "(collection: #{collection}, total: #{result.total}): #{result.assigned.join(', ')}"
    end
  end

  desc "List simulated NFTs of a wallet: simulation:list[wallet]"
  task :list, [:wallet] => :environment do |_t, args|
    simulation_run do
      wallet = Simulation.normalize_wallet!(args[:wallet])
      nfts = Simulation::ListCards.call(wallet: wallet)
      puts "#{nfts.size} card(s) for #{wallet}"
      nfts.each { |n| puts "  #{n.collection}##{n.token_id}  #{n.name}  burn_power=#{n.burn_power}  #{n.status}" }
    end
  end

  desc "Delete all simulated NFTs of a wallet: simulation:reset[wallet]"
  task :reset, [:wallet] => :environment do |_t, args|
    simulation_run do
      wallet = Simulation.normalize_wallet!(args[:wallet])
      puts "Deleted #{Simulation::ResetCards.call(wallet: wallet)} card(s) for #{wallet}"
    end
  end
end
