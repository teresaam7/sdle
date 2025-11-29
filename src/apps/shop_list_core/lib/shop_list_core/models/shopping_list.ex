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


  #list = ShoppingList.ListCRDT.remove_item(list, 2, "id do item" )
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


  #list = ShoppingList.ListCRDT.update_name(list, "Weekly Groceries", 3)
  def update_name(list, new_name, timestamp) do
    %{list |
      name_lww: LWWRegister.new(new_name, timestamp),
      timestamp: timestamp
    }
  end



  #list1 = ShoppingList.ListCRDT.new("Lista Fixe", 0)
  #list1 = ShoppingList.ListCRDT.add_item(list1, "Milk", 1, 2)
  #list1 = ShoppingList.ListCRDT.add_item(list1, "Banana", 2, 6)
  #list2 = ShoppingList.ListCRDT.remove_item(list1, 1, "id da banana" )
  #list2 = ShoppingList.ListCRDT.update_name(list2, "Lista Menos Fixe", 2)

  #merged = ShoppingList.ListCRDT.merge(list1, list2)
  #isto testa o tumbstone lww e update name

  def merge(list1, list2) do
    merged_name = LWWRegister.merge(list1.name_lww, list2.name_lww)

    merged_tombstone = MapSet.union(list1.tombstone, list2.tombstone)

    merged_items = Map.merge(list1.items, list2.items, fn _key, item1, item2 ->
      merge_items(item1, item2)end)

    merged_items = Map.reject(merged_items, fn {item_id, _item} ->
      MapSet.member?(merged_tombstone, item_id)
    end)

    merged_timestamp = max(list1.timestamp, list2.timestamp)

    %__MODULE__{
      id: list1.id,
      name_lww: merged_name,
      items: merged_items,
      tombstone: merged_tombstone,
      timestamp: merged_timestamp
    }
  end

  # PLACEHOLDER FOR ITEM MERGE FALTA ADICIONAR AS CENAS RELATEDS AOS OUTROS CRDTS
  defp merge_items(item1, item2) do
    merged_name = LWWRegister.merge(item1.name_lww, item2.name_lww)

    %{item1 |
      name_lww: merged_name
      # quantity_pn, acquired_pn, checked_ew will be merged once those CRDTs are implemented
    }
  end


  #def update_item(list, item_id, changes, timestamp) do
  #end
end
