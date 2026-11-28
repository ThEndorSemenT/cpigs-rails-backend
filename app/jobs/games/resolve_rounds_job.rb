module Games
  class ResolveRoundsJob < ApplicationJob
    queue_as :game_resolution

    def perform(session_id)
      session = GameSession.find_by(id: session_id)
      return unless session

      Games::ResolveRounds.new(session).call
    end
  end
end
