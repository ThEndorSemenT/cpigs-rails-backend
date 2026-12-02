# Full-size image URL per minted token, synced from OpenSea. Stores the URL without a width
# parameter, so the thumbnail size is chosen when it is served.
class CreateNftThumbnails < ActiveRecord::Migration[8.1]
  def change
    create_table :nft_thumbnails do |t|
      t.string :collection, null: false
      t.string :token_id, null: false
      t.string :image_url, null: false
      t.timestamps
    end
    add_index :nft_thumbnails, %i[collection token_id], unique: true
  end
end
