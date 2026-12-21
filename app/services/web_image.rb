# Turns an uploaded picture into the version worth keeping: WebP, at most MAX_SIDE
# pixels on the longest side, upright, and without metadata (phone photos carry GPS).
# The original is not stored.
class WebImage
  Error = Class.new(StandardError)

  MAX_SIDE = 1200
  QUALITY = 80
  MAX_BYTES = 10.megabytes # nginx's client_max_body_size
  CONTENT_TYPES = %w[image/jpeg image/png image/webp].freeze

  # `source` is an uploaded file, a File or a path. Returns attachable options.
  def self.from(source)
    path = Pathname(source.respond_to?(:path) ? source.path : source)
    name = source.try(:original_filename) || path.basename.to_s

    raise Error, "must be a JPEG, PNG or WebP picture" unless CONTENT_TYPES.include?(Marcel::MimeType.for(path))
    raise Error, "must be smaller than #{MAX_BYTES / 1.megabyte} MB" if path.size > MAX_BYTES

    { io: convert(path), filename: "#{File.basename(name, '.*')}.webp", content_type: "image/webp" }
  end

  def self.convert(path)
    require "image_processing/vips"

    ImageProcessing::Vips
      .source(path.to_s)
      .resize_to_limit(MAX_SIDE, MAX_SIDE)
      .convert("webp")
      .saver(quality: QUALITY, strip: true)
      .call
  rescue ::Vips::Error
    raise Error, "could not be read as a picture"
  end
  private_class_method :convert
end
