require "rails_helper"

RSpec.describe AdminUser, type: :model do
  it "has a valid factory" do
    expect(build(:admin_user)).to be_valid
  end

  it "requires a unique email" do
    create(:admin_user, email: "a@example.com")
    expect(build(:admin_user, email: "A@example.com")).not_to be_valid
  end

  it "requires a password of at least 12 characters" do
    expect(build(:admin_user, password: "short")).not_to be_valid
  end

  it "locks after too many failed attempts" do
    admin = create(:admin_user)
    10.times { admin.valid_for_authentication? { false } }
    expect(admin.reload.access_locked?).to be(true)
  end
end
