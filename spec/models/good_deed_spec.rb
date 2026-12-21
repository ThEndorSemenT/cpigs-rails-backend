require "rails_helper"

RSpec.describe GoodDeed do
  it "stores a WebP of at most 1200px instead of the upload" do
    photo = create(:good_deed).photo
    stored = Vips::Image.new_from_buffer(photo.download, "")

    expect(photo.filename.to_s).to eq("deed.webp")
    expect(photo.content_type).to eq("image/webp")
    expect([stored.width, stored.height]).to eq([1200, 675])
  end

  it "needs a picture and a text in at least one language" do
    deed = build(:good_deed, photo: nil, text_pt: "", text_en: "")

    expect(deed).not_to be_valid
    expect(deed.errors[:photo]).to include("is required")
    expect(deed.errors[:base]).to be_present
    expect(build(:good_deed, text_pt: nil, text_en: "Be kind")).to be_valid
  end

  it "rejects a file that is not a picture" do
    deed = build(:good_deed, photo: Rails.root.join("Gemfile"))

    expect(deed).not_to be_valid
    expect(deed.errors[:photo]).to include("must be a JPEG, PNG or WebP picture")
  end

  it "keeps the current picture when none is chosen" do
    deed = create(:good_deed)

    expect { deed.update!(photo: "", text_en: "Be kind") }.not_to change { deed.photo.blob.id }
  end

  it "allows one deed per day" do
    create(:good_deed, date: "2026-03-01")

    expect(build(:good_deed, date: "2026-03-01")).not_to be_valid
  end

  it "falls back to the other language" do
    deed = build(:good_deed, text_pt: "Olá", text_en: nil)
    expect(deed.localized_text(:en)).to eq("Olá")

    deed.assign_attributes(text_pt: "", text_en: "Hello")
    expect(deed.localized_text(:pt)).to eq("Hello")
  end
end
