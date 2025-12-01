defmodule ClientManager do
  alias Item
  alias ShopListCore.ListCRDT

  def create_list(name, timestamp) do
      ListCRDT.new(name, timestamp)
  end
end
