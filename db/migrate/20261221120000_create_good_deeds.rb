# One good deed per day. The picture is an Active Storage attachment.
class CreateGoodDeeds < ActiveRecord::Migration[8.1]
  def change
    create_table :good_deeds do |t|
      t.date    :date, null: false
      t.text    :text_pt
      t.text    :text_en
      t.string  :post_url
      t.boolean :published, null: false, default: true
      t.timestamps
    end
    add_index :good_deeds, :date, unique: true
  end
end
