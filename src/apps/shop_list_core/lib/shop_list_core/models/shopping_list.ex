defmodule ShoppingList.ListCRDT do
  @moduledoc """
  Shopping List with CRDT support for conflict resolution.
  """

  alias ShoppingList.ItemCRDT
  alias ShoppingList.LWWRegister

  defstruct [
    :id,
    :name_lww,     # LWWRegister for name
    :items,
    :tombstone,    # MapSet of deleted item_ids
    :timestamp     # last modified timestamp
  ]


  #list = ShoppingList.ListCRDT.new("Lista Fixe", 0)
  def new(name, timestamp) do
    %__MODULE__{
      id: UUID.uuid4(),
      name_lww: LWWRegister.new(name, timestamp),
      items: %{},
      tombstone: MapSet.new(),
      timestamp: timestamp
    }
  end


  #list = ShoppingList.ListCRDT.add_item(list, "Milk", 1, 2)
  def add_item(list, item_name, timestamp, quantity \\ 1) do
    item = ItemCRDT.new(item_name, timestamp, quantity)

    %{list |
      items: Map.put(list.items, item.id, item),
      tombstone: MapSet.delete(list.tombstone, item.id),
      timestamp: timestamp
    }
  end


  #list = ShoppingList.ListCRDT.remove_item(list, 1, "id do item" )
  def remove_item(list, timestamp, item_id) do
    %{list |
      items: Map.delete(list.items, item_id),
      tombstone: MapSet.put(list.tombstone, item_id),
      timestamp: timestamp
    }
  end

  #list = ShoppingList.ListCRDT.get_items(list)
  def get_items(list) do
    list.items
    |> Map.values()
    |> Enum.reject(fn item -> MapSet.member?(list.tombstone, item.id) end)
  end


  #def update_name(list, new_name, timestamp) do
  #end

  #def update_item(list, item_id, changes, timestamp) do
  #end

  #def merge(list1, list2) do
  #end
end
