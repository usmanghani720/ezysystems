# Links a vendor's customer record to the customer's own login (User with role "customer").
# customers.user_id stays the VENDOR; login_user_id is the person who signs in.
class AddLoginUserIdToCustomers < ActiveRecord::Migration[7.2]
  def change
    add_column :customers, :login_user_id, :bigint
    add_index  :customers, :login_user_id, unique: true
  end
end
