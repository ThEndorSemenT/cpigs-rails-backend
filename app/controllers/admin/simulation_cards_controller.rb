module Admin
  # Assign / list / reset simulated NFTs of a wallet (port of the
  # `simulation:*` rake tasks, backed by the same Simulation::* services).
  class SimulationCardsController < Admin::ApplicationController
    rescue_from Simulation::BlockedError do |e|
      redirect_to admin_root_path, alert: e.message
    end

    before_action { Simulation.ensure_tooling_allowed! }

    def show
      @wallet      = params[:wallet].to_s.strip
      @collections = Simulation::Catalog.collections
      return if @wallet.blank?

      @cards = Simulation::ListCards.call(wallet: @wallet)
    rescue ArgumentError => e
      flash.now[:alert] = e.message
    end

    def create
      wallet     = params[:wallet].to_s.strip
      count      = Integer(params[:count].to_s, exception: false)
      collection = params[:collection].presence || Simulation.collection

      return back_with(wallet, alert: "Count must be a positive integer") unless count&.positive?

      result = Simulation::AssignCards.call(wallet: wallet, count: count, collection: collection)
      log "assigned #{result.assigned.size}/#{result.requested} cards (#{collection}) to #{wallet}"
      back_with(wallet, notice: "Assigned #{result.assigned.size}/#{result.requested} new cards " \
                                "(collection: #{collection}, total: #{result.total})")
    rescue Simulation::Catalog::UnknownCollection, ArgumentError => e
      back_with(wallet, alert: e.message)
    end

    def destroy
      wallet  = params[:wallet].to_s.strip
      deleted = Simulation::ResetCards.call(wallet: wallet)
      log "reset #{deleted} cards of #{wallet}"
      back_with(wallet, notice: "Deleted #{deleted} card(s)")
    rescue ArgumentError => e
      back_with(wallet, alert: e.message)
    end

    private

    def back_with(wallet, **flash)
      redirect_to admin_simulation_cards_path(wallet: wallet.presence), **flash
    end

    def log(message)
      Rails.logger.info("[admin] #{current_admin_user.email}: #{message}")
    end
  end
end
