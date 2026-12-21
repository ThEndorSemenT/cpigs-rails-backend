module Admin
  class GoodDeedsController < Admin::ApplicationController
    private

    # Newest day first.
    def default_sorting_attribute
      :date
    end

    def default_sorting_direction
      :desc
    end

    def scoped_resource
      GoodDeed.with_attached_photo
    end
  end
end
