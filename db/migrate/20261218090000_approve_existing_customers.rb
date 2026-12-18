# Customers are approved automatically (see User). Approve the customer logins that already exist.
class ApproveExistingCustomers < ActiveRecord::Migration[7.2]
  def up
    execute "UPDATE users SET approved = TRUE WHERE role = 'customer' AND approved IS NOT TRUE"
  end

  def down
    # Nothing to undo: we don't know which customers were unapproved before.
  end
end
