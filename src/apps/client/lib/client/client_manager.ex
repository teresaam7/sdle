defmodule ClientManager do
  alias Item
  alias ShoppingList.ListCRDT

  def create_list(name, timestamp) do
      ListCRDT.new(name, timestamp)
  end
end
