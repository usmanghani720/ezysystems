class AddAdvancedFraudSignalToUsers < ActiveRecord::Migration[7.2]
  def change
    add_column :users, :advanced_fraud_signal, :boolean, default: false, null: false
  end
end
