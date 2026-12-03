# An association/cause that receives the proceeds of burned NFTs. Only approved
# charities are public (see Api::V1::CharitiesController).
class Charity < ApplicationRecord
  validates :name, presence: true
  validates :wallet_address, presence: true, uniqueness: true,
                             format: { with: Simulation::WALLET_FORMAT, allow_blank: true }

  before_validation { self.wallet_address = wallet_address.to_s.strip.downcase }

  scope :approved, -> { where(approved: true) }
  scope :public_order, -> { order(highlighted: :desc, name: :asc) }
end
