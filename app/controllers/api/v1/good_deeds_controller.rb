module Api
  module V1
    # GET /api/v1/good_deeds?lang=pt|en — published deeds up to today, oldest first.
    # `text` is in the requested language (Portuguese by default), or in the other
    # one when that is missing (see GoodDeed#localized_text).
    class GoodDeedsController < ApiController
      def index
        deeds = GoodDeed.visible.order(:date).with_attached_photo
        render json: { good_deeds: deeds.map { |deed| serialize(deed) } }
      end

      private

      def serialize(deed)
        { date: deed.date.iso8601,
          text: deed.localized_text(params[:lang] == "en" ? :en : :pt),
          post_url: deed.post_url.presence,
          image_url: deed.photo.attached? ? rails_storage_proxy_url(deed.photo) : nil }
      end
    end
  end
end
