class Invoice < ApplicationRecord
  # customer_id holds customers.id (as a string)
  def customer_record
    Customer.find_by(id: customer_id)
  end
end
