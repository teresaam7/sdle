defmodule ShopListCore.List do
  @moduledoc """
  Shopping List with CRDT support for conflict resolution.
  """

  require Logger

  alias ShopListCore.Item
  alias ShopListCore.LWWRegister
  alias ShopListCore.PNCounter

  defstruct [
    :id,
    :name_lww,     # LWWRegister for list name
    :items,        # Map: %{item_id => item}
    :tombstone     # MapSet of deleted item_ids
  ]

  @doc  "Creates a new shopping list"
  def new(id, name, client_id) do
    %__MODULE__{
      id: id,
      name_lww: LWWRegister.new(name, 0, client_id),
      items: %{},
      tombstone: MapSet.new()
    }
  end

  @doc "Updates the list name with a new LWW timestamp"
  def update_name(list, new_name, client_id) do
    last_timestamp = list.name_lww.timestamp

    %{list |
      name_lww: LWWRegister.new(new_name, last_timestamp + 1, client_id)
    }
  end

  @doc "Adds an item to the list and removes it from tombstone"
  def add_item(list, item_data) do
    item = Item.new(
      item_data.id,
      item_data.name,
      item_data.quantity,
      item_data.acquired,
      item_data.client_id
    )

    %{list |
      items: Map.put(list.items, item.id, item),
      tombstone: MapSet.delete(list.tombstone, item.id)
    }
  end

  @doc "Marks an item as deleted by adding to tombstone"
  def remove_item(list, item_id) do
    %{list |
      tombstone: MapSet.put(list.tombstone, item_id)
    }
  end

  @doc "Updates an existing item in the list"
  def update_item(list, item_id, item_data) do
    case Map.get(list.items, item_id) do
      nil ->
        Logger.warning("Item #{item_id} not found")
        list

      item ->
        updated_item = Item.update(item, item_data)
        new_items = Map.put(list.items, item_id, updated_item)

        %{list |
          items: new_items
        }
    end
  end

  @doc "Returns all items excluding tombstoned ones"
  def get_items(list) do
    list.items
    |> Map.values()
    |> Enum.reject(fn item -> MapSet.member?(list.tombstone, item.id) end)
  end

  @doc "Merges two shopping lists using CRDT semantics"
  def merge(list1, list2) do
    merged_name = LWWRegister.merge(list1.name_lww, list2.name_lww)

    merged_items = Map.merge(list1.items, list2.items, fn _key, item1, item2 ->
      merge_items(item1, item2)end)

    merged_tombstone = MapSet.union(list1.tombstone, list2.tombstone)

    %__MODULE__{
      id: list1.id,
      name_lww: merged_name,
      items: merged_items,
      tombstone: merged_tombstone
    }
  end


  defp merge_items(item1, item2) do
    merged_name = LWWRegister.merge(item1.name_lww, item2.name_lww)
    merged_quantity = PNCounter.merge(item1.quantity_pn, item2.quantity_pn)
    merged_acquired = PNCounter.merge(item1.acquired_pn, item2.acquired_pn)

    %Item {
      id: item1.id,
      name_lww: merged_name,
      quantity_pn: merged_quantity,
      acquired_pn: merged_acquired
    }
  end
end
