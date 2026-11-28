# Enqueued for `move_deadline_at` when a session becomes active. If moves are still
# pending then, the session is expired, or in the pick phase of a multi-round game the late player
# forfeits the remaining rounds (Games::MoveTimeout). Idempotent.
module Games
  class MoveDeadlineJob < ApplicationJob
    queue_as :game_resolution

    def perform(session_id)
      session = GameSession.find_by(id: session_id)
      return unless session&.move_deadline_at && session.move_deadline_at.past?

      Games::MoveTimeout.new(session).call
    end
  end
end
