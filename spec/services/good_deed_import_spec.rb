require "rails_helper"

RSpec.describe GoodDeedImport do
  it "creates the archive's deeds once and reports missing pictures" do
    Tempfile.create([ "archive", ".json" ]) do |file|
      file.write({ "2026-02-01" => { image: "/deed.jpg", text: "Olá", url: "https://x.com/a/status/1" },
                   "2026-02-02" => { image: "/nope.jpg", text: "Olá" } }.to_json)
      file.flush
      run = -> { described_class.call(archive: file.path, public_dir: Rails.root.join("spec/fixtures/files")) }

      first = run.call
      expect([first.created, first.skipped, first.failed.keys]).to eq([1, 0, ["2026-02-02"]])
      expect(run.call.skipped).to eq(1)
      expect(GoodDeed.find_by!(date: "2026-02-01").text_pt).to eq("Olá")
    end
  end
end
