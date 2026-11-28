module Api
  module V1
    # POST /api/v1/matchmaking
    # Body: { game_type: "logic" }
    # Header: Authorization: Bearer <token>
    class MatchmakingController < ApiController
      before_action :require_player!

      def create
        game_type = params.require(:game_type)
        result = Matchmaking::JoinGame.new(
          player: current_player, game_type: game_type, simulation: Current.simulation
        ).call
        session = result.session
        render json: {
          session_id:        session.to_param,
          public_id:         session.public_id,
          matchmaking_token: session.matchmaking_token,
          status:            session.status,
          matched:           result.matched,
          vs_cpu:            session.is_vs_cpu,
          game_type:         session.game_type,
          simulation:        session.simulation?
        }.merge(session.timing_json), status: :created
      rescue Matchmaking::JoinGame::ConsentRequired => e
        render json: { error: e.message, code: "game_consent_required" }, status: :forbidden
      rescue Blockchain::Cpigs::Error => e
        Rails.logger.error("[Matchmaking] chain check failed: #{e.class}: #{e.message}")
        render_error "Could not verify game consent, try again", status: :service_unavailable
      rescue ArgumentError => e
        render_error e.message
      rescue ActiveRecord::RecordInvalid => e
        render_error e.message
      end
    end
  end
end
