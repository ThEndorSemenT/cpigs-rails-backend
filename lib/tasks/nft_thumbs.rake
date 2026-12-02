require "json"
require "net/http"
require "uri"

namespace :nft do
  desc "Sync full-size image URLs of minted tokens from OpenSea into nft_thumbnails (uses OPENSEA_API_KEY if set, else an instant key)"
  task sync_thumbs: :environment do
    # An OPENSEA_API_KEY in the environment wins. Otherwise an instant key is
    # created for this run (no account needed; it expires after 7 days).
    create_instant_key = lambda do
      response = Net::HTTP.post(URI("https://api.opensea.io/api/v2/auth/keys"), "", "Content-Type" => "application/json")
      raise "could not create an OpenSea API key: HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

      JSON.parse(response.body).fetch("api_key")
    end
    api_key = ENV["OPENSEA_API_KEY"].presence || create_instant_key.call
    slug = ENV.fetch("OPENSEA_COLLECTION_SLUG", "cpigs-collection-879234287")

    minted = {}
    cursor = nil
    loop do
      uri = URI("https://api.opensea.io/api/v2/collection/#{slug}/nfts")
      params = { limit: 50 }
      params[:next] = cursor if cursor
      uri.query = URI.encode_www_form(params)

      request = Net::HTTP::Get.new(uri, "X-API-KEY" => api_key, "accept" => "application/json")
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, read_timeout: 60) { |http| http.request(request) }
      raise "OpenSea returned HTTP #{response.code}: #{response.body.to_s[0, 200]}" unless response.is_a?(Net::HTTPSuccess)

      body = JSON.parse(response.body)
      body.fetch("nfts", []).each { |nft| minted[nft["identifier"]] = nft["image_url"] if nft["image_url"].present? }
      cursor = body["next"]
      break if cursor.blank?
    end

    now = Time.current
    rows = minted.map do |token_id, image_url|
      { collection: slug, token_id: token_id, image_url: image_url, created_at: now, updated_at: now }
    end
    NftThumbnail.upsert_all(rows, unique_by: %i[collection token_id]) if rows.any?

    puts "Synced #{rows.size} minted token(s) for #{slug}"
  end
end
