# The good deed of a day: a picture and its text, shown on the site's deeds wall
# (see Api::V1::GoodDeedsController). A deed dated in the future stays hidden
# until that day, so they can be scheduled ahead.
class GoodDeed < ApplicationRecord
  # The site's audience decides when a day starts.
  TIME_ZONE = "Europe/Lisbon"

  has_one_attached :photo

  validates :date, presence: true, uniqueness: true
  validates :post_url, format: { with: %r{\Ahttps?://\S+\z}, allow_blank: true }
  validate :text_in_some_language
  validate :usable_photo

  scope :visible, -> { where(published: true, date: ..Time.find_zone!(TIME_ZONE).today) }

  # Stores the web-optimised version of the upload instead of the upload itself.
  # A blank value (form sent without choosing a file) keeps the current picture.
  def photo=(source)
    return if source.blank?

    @photo_error = nil
    super(WebImage.from(source))
  rescue WebImage::Error => e
    @photo_error = e.message
  end

  # Each language falls back to the other when it is missing.
  def localized_text(locale)
    preferred, other = locale.to_sym == :en ? [text_en, text_pt] : [text_pt, text_en]
    preferred.presence || other
  end

  private

  def text_in_some_language
    return if text_pt.present? || text_en.present?

    errors.add(:base, "Write the text in Portuguese, in English, or both")
  end

  def usable_photo
    if @photo_error
      errors.add(:photo, @photo_error)
    elsif !photo.attached?
      errors.add(:photo, "is required")
    end
  end
end
