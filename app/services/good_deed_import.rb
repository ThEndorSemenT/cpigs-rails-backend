# One-off import of the frontend's ui/components/homepage/archive.json and its
# pictures. Days that already exist are skipped, so it is safe to run again.
class GoodDeedImport
  Result = Struct.new(:created, :skipped, :failed)

  # `public_dir` is the folder the archive's image paths are relative to.
  def self.call(archive:, public_dir:)
    result = Result.new(0, 0, {})

    JSON.parse(File.read(archive)).sort.each do |date, entry|
      next result.skipped += 1 if GoodDeed.exists?(date: date)

      image = File.join(public_dir, entry.fetch("image"))
      next result.failed[date] = "missing picture #{image}" unless File.file?(image)

      deed = GoodDeed.new(date: date, text_pt: entry["text"], text_en: entry["textEn"],
                          post_url: entry["url"], photo: Pathname(image))
      deed.save ? result.created += 1 : result.failed[date] = deed.errors.full_messages.to_sentence
    end

    result
  end
end
