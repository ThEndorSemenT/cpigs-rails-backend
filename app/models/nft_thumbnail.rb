# Full-size image URL for a minted token, as reported by OpenSea. Thumbnails are
# built from it when served, with the width chosen by the request.
class NftThumbnail < ApplicationRecord
  DEFAULT_WIDTH = 200
  MAX_WIDTH = 1000

  validates :collection, :token_id, :image_url, presence: true
  validates :token_id, uniqueness: { scope: :collection }

  # Returns a URL for the thumbnail at the requested width, or nil when the
  # image_url is missing. Clamps the width to 1..MAX_WIDTH.
  def self.thumb_url_for(image_url, width = DEFAULT_WIDTH)
    return if image_url.blank?

    width = width.to_i
    width = DEFAULT_WIDTH unless width.between?(1, MAX_WIDTH)
    separator = image_url.include?("?") ? "&" : "?"
    "#{image_url}#{separator}w=#{width}"
  end
end
