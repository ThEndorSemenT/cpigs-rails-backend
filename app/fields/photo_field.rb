require "administrate/field/base"

# A single Active Storage picture: file input in forms, preview elsewhere.
class PhotoField < Administrate::Field::Base
  def attached?
    data.attached? && data.blob.persisted?
  end
end
