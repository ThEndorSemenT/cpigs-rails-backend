# Associations/causes that receive the proceeds of burned NFTs.
#
# Deliberately NOT stored: the Polygonscan link (derived from wallet_address) and the
# total donated (derived on-chain; a stored copy would go stale).
class CreateCharities < ActiveRecord::Migration[8.1]
  def change
    create_table :charities do |t|
      t.string  :name, null: false
      t.string  :wallet_address, null: false
      t.text    :description
      t.string  :sector
      t.text    :postal_address
      t.string  :contact_person  # private: admin only
      t.string  :contact         # private: admin only
      t.boolean :approved, null: false, default: false
      t.boolean :highlighted, null: false, default: false
      t.timestamps
    end
    add_index :charities, :wallet_address, unique: true
    add_index :charities, %i[approved highlighted]
  end
end
