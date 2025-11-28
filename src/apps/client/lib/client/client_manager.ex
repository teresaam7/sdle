defmodule ClientManager do
  alias Item
  alias ShoppingList.List

  def create_list(name, timestamp) do
      List.new(name, timestamp)
  end
end
