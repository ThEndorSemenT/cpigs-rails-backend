module Api
  module V1
    # GET /api/v1/charities — approved charities that receive burn proceeds.
    # `specimen` is true wherever simulation is allowed (staging): the data is not real.
    # Private fields (contact, contact_person) are never exposed.
    class CharitiesController < ApiController
      def index
        render json: {
          specimen:  Simulation.allowed?,
          charities: Charity.approved.public_order.map { |c| serialize(c) }
        }
      end

      private

      def serialize(charity)
        { id: charity.id, name: charity.name, sector: charity.sector,
          description: charity.description, address: charity.postal_address,
          wallet_address: charity.wallet_address, highlighted: charity.highlighted }
      end
    end
  end
end
