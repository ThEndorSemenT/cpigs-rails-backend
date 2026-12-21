FactoryBot.define do
  factory :good_deed do
    sequence(:date) { |n| Date.new(2026, 1, 1) + n }
    text_pt { "Faz algo de bom" }
    photo { Rails.root.join("spec/fixtures/files/deed.jpg") }
  end
end
