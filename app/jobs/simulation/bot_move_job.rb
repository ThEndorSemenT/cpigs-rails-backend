# Enqueued when the bot joins a simulated session and after each move of its opponent. Idempotent.
module Simulation
  class BotMoveJob < ApplicationJob
    queue_as :game_resolution

    def perform(session_id)
      session = GameSession.find_by(id: session_id)
      Simulation::Bot.play(session) if session && %w[active playing].include?(session.status)
    end
  end
end
