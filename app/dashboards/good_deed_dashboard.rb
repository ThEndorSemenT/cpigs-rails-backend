require "administrate/base_dashboard"

class GoodDeedDashboard < Administrate::BaseDashboard
  ATTRIBUTE_TYPES = {
    id: Field::Number,
    date: Field::Date,
    photo: PhotoField,
    text_pt: Field::Text,
    text_en: Field::Text,
    post_url: Field::Url,
    published: Field::Boolean,
    created_at: Field::DateTime,
    updated_at: Field::DateTime
  }.freeze

  COLLECTION_ATTRIBUTES = %i[photo date text_pt text_en published].freeze

  SHOW_PAGE_ATTRIBUTES = %i[id date photo text_pt text_en post_url published created_at updated_at].freeze

  FORM_ATTRIBUTES = %i[date photo text_pt text_en post_url published].freeze

  COLLECTION_FILTERS = {
    hidden: ->(resources) { resources.where(published: false) },
    scheduled: ->(resources) { resources.where(date: Time.find_zone!(GoodDeed::TIME_ZONE).today.tomorrow..) },
    missing_english: ->(resources) { resources.where(text_en: [nil, ""]) }
  }.freeze

  def display_resource(good_deed)
    "Good deed of #{good_deed.date}"
  end
end
