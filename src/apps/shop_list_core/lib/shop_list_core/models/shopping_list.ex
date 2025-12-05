defmodule ShopListCore.ListCRDT do
  @moduledoc """
  Shopping List with CRDT support for conflict resolution.
  """

  require Logger

  alias ShopListCore.ItemCRDT
  alias ShopListCore.LWWRegister
  alias ShopListCore.PNCounter
  alias ShopListCore.EWFlag

  defstruct [
    :id,
    :name_lww,     # LWWRegister for name
    :items,
    :tombstone,    # MapSet of deleted item_ids
    :timestamp,     # last modified timestamp
    :replica_id    # Server id
  ]


  def new(id, name, replica_id) do
    %__MODULE__{
      id: id,
      name_lww: LWWRegister.new(name, 0),
      items: %{},
      tombstone: MapSet.new(),
      timestamp: 0,
      replica_id: replica_id
    }
  end


  def add_item(list, item_data, replica_id) do
    item_id = Map.get(item_data, :id)  
    item = ItemCRDT.new(item_data.name, item_data.quantity, item_data.client_id, item_id)

    %{list |
      items: Map.put(list.items, item.id, item),
      tombstone: MapSet.delete(list.tombstone, item.id),
      timestamp: list.timestamp + 1,
      replica_id: replica_id
    }
  end

  def remove_item(list, item_id) do
    %{list |
      items: Map.delete(list.items, item_id),
      tombstone: MapSet.put(list.tombstone, item_id),
      timestamp: list.timestamp + 1
    }
  end

  def update_item(list, item_id, item_data, replica_id) do
    case Map.get(list.items, item_id) do
      nil ->
        Logger.warning("Item #{item_id} not found")
        list

      item ->
        updated_item = ItemCRDT.update(item, item_data)
        new_items = Map.put(list.items, item_id, updated_item)

        %{list |
          items: new_items,
          timestamp: list.timestamp + 1,
          replica_id: replica_id
        }
    end
  end


  #list = ShopListCore.ListCRDT.get_items(list)
  def get_items(list) do
    list.items
    |> Map.values()
    |> Enum.reject(fn item -> MapSet.member?(list.tombstone, item.id) end)
  end


  #list = ShopListCore.ListCRDT.update_name(list, "Weekly Groceries", 3)
  def update_name(list, new_name, timestamp) do
    %{list |
      name_lww: LWWRegister.new(new_name, timestamp),
      timestamp: timestamp
    }
  end



  #list1 = ShopListCore.ListCRDT.new("Lista Fixe", 0)
  #list1 = ShopListCore.ListCRDT.add_item(list1, "Milk", 1, 2)
  #list1 = ShopListCore.ListCRDT.add_item(list1, "Banana", 2, 6)
  #list2 = ShopListCore.ListCRDT.remove_item(list1, 1, "id da banana" )
  #list2 = ShopListCore.ListCRDT.update_name(list2, "Lista Menos Fixe", 2)

  #merged = ShopListCore.ListCRDT.merge(list1, list2)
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
      timestamp: merged_timestamp,
      replica_id: list1.replica_id
    }
  end

  defp merge_items(item1, item2) do
    merged_name = LWWRegister.merge(item1.name_lww, item2.name_lww)
    merged_quantity = PNCounter.merge(item1.quantity_pn, item2.quantity_pn)
    merged_acquired = PNCounter.merge(item1.acquired_pn, item2.acquired_pn)
    merged_checked = EWFlag.merge(item1.checked_ew, item2.checked_ew)

    %ItemCRDT {
      id: item1.id,
      name_lww: merged_name,
      quantity_pn: merged_quantity,
      acquired_pn: merged_acquired,
      checked_ew: merged_checked
    }
  end

end
