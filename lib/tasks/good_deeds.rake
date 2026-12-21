namespace :good_deeds do
  desc "Import the frontend's archive: rake good_deeds:import ARCHIVE=…/archive.json PUBLIC_DIR=…/public"
  task import: :environment do
    result = GoodDeedImport.call(archive: ENV.fetch("ARCHIVE"), public_dir: ENV.fetch("PUBLIC_DIR"))

    puts "Created #{result.created}, skipped #{result.skipped} existing, failed #{result.failed.size}"
    result.failed.each { |date, reason| puts "  #{date}: #{reason}" }
    abort if result.failed.any?
  end
end
