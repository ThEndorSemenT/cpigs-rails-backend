require "json"
require "net/http"
require "uri"
require "yaml"

namespace :nft do
  desc "Add thumb_url to catalog entries whose tokens OpenSea has minted (uses OPENSEA_API_KEY if set, else an instant key)"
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
    thumb_width = ENV.fetch("NFT_THUMB_WIDTH", "200")
    catalog_path = Rails.root.join("config/simulation/collections/#{slug}.yml").to_s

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

    entries = YAML.load_file(catalog_path)
    updated = 0
    entries.each do |entry|
      image = minted[entry["token_id"]]
      if image
        separator = image.include?("?") ? "&" : "?"
        entry["thumb_url"] = "#{image}#{separator}w=#{thumb_width}"
        updated += 1
      else
        entry.delete("thumb_url")
      end
    end

    header = File.readlines(catalog_path).take_while { |line| line.start_with?("#") }.join
    body = entries.map do |entry|
      fields = %w[token_id name image burn_power thumb_url].filter_map do |key|
        next unless entry.key?(key)

        value = entry[key]
        "#{key}: #{value.is_a?(String) ? value.to_json : value}"
      end
      "- #{fields.join("\n  ")}"
    end
    File.write(catalog_path, "#{header}#{body.join("\n")}\n")

    puts "OpenSea reports #{minted.size} minted token(s); #{updated} catalog entr#{updated == 1 ? 'y' : 'ies'} now have thumb_url"
  end
end
