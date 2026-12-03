FactoryBot.define do
  factory :charity do
    sequence(:name) { |n| "Charity #{n}" }
    wallet_address { "0x#{SecureRandom.hex(20)}" }
    approved { true }
  end
end
