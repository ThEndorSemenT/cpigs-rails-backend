module Api
  module V1
    # GET  /api/v1/game_sessions/:id
    # POST /api/v1/game_sessions/:id/moves
    # Header: Authorization: Bearer <token>
    class GameSessionsController < ApiController
      before_action :require_player!
      before_action :load_session

      def show
        render json: session_json
      end

      def submit_move
        result = Games::SubmitMove.new(
          session:   @session,
          player:    current_player,
          move_type: params.require(:move_type),
          payload:   params.require(:payload).to_unsafe_h
        ).call

        if result.error
          # retryable = our side failed (e.g. RPC down while verifying cards), not the player's move
          render_error result.error, status: result.retryable ? :service_unavailable : :unprocessable_entity
        else
          body = {
            move_id:              result.move.id,
            sequence:             result.move.sequence,
            resolution_triggered: result.resolution_triggered
          }
          body[:result] = result.game_result.result_payload if result.game_result
          render json: body, status: :created
        end
      end

      private

      def load_session
        @session = GameSession.find_by_param(params[:id] || params[:game_session_id])
        # A session is only reachable by requests of the same mode. This is what
        # stops `sim` tokens (no wallet proof) from touching real sessions, and
        # real-mode requests from touching simulated ones.
        unless @session && @session.simulation? == Current.simulation
          render_error("Session not found", status: :not_found)
        end
      end

      def session_json
        {
          id:         @session.to_param,
          public_id:  @session.public_id,
          game_type:  @session.game_type,
          simulation: @session.simulation?,
          status:     @session.status,
          is_vs_cpu:  @session.is_vs_cpu,
          player1:    @session.player1.wallet_address,
          player2:    @session.player2&.wallet_address,
          created_at: @session.created_at,
          state:      @session.engine.public_state(current_player),
          result:     @session.game_result&.result_payload
        }.merge(@session.timing_json)
      end
    end
  end
end
