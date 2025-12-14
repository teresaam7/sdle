defmodule ShopListCore.Item do
  @moduledoc """
  Item with CRDT metadata for conflict resolution.
  """

  alias ShopListCore.LWWRegister
  alias ShopListCore.PNCounter

  defstruct [
    :id,
    :name_lww,      # LWWRegister - contains name + timestamp
    :quantity_pn,   # PNCounter - contains quantity value
    :acquired_pn    # PNCounter - contains acquired value
  ]

  @doc "Creates a new item with CRDT metadata"
  def new(id, name, quantity, acquired, client_id) do
    acquired_pn = if acquired > 0 do
      PNCounter.new(floor: 0) |> PNCounter.increment(client_id, acquired)
    else
      PNCounter.new(floor: 0)
    end

    %__MODULE__{
      id: id,
      name_lww: LWWRegister.new(name, 0, client_id),
      quantity_pn: PNCounter.new(floor: 0) |> PNCounter.increment(client_id, quantity),
      acquired_pn: acquired_pn
    }
  end

  @doc "Updates item fields based on provided data"
  def update(item, item_data) do
    item
    |> update_name(item_data)
    |> update_quantity(item_data)
    |> update_acquired(item_data)
  end

  @doc "Returns true if quantity equals acquired"
  def checked?(item) do
    PNCounter.value(item.quantity_pn) == PNCounter.value(item.acquired_pn)
  end

  defp update_name(item, updates) do
    if Map.has_key?(updates, :item_name) do
      %{item |
        name_lww: LWWRegister.new(updates.item_name, item.name_lww.timestamp + 1, updates.client_id)
      }
    else
      item
    end
  end

  defp update_quantity(item, %{client_id: _} = updates) do
    counter = item.quantity_pn

    counter =
      if Map.has_key?(updates, :incremented_quantity) do
        PNCounter.increment(counter, updates.client_id, updates.incremented_quantity)
      else
        counter
      end

    counter =
      if Map.has_key?(updates, :decremented_quantity) do
        PNCounter.decrement(counter, updates.client_id, updates.decremented_quantity)
      else
        counter
      end

    %{item | quantity_pn: counter}
  end

  defp update_quantity(_item, _updates) do
    raise "client_id is required in updates"
  end

  defp update_acquired(item, %{client_id: _} = updates) do
    counter = item.acquired_pn

    counter =
      if Map.has_key?(updates, :incremented_acquired) do
        PNCounter.increment(counter, updates.client_id, updates.incremented_acquired)
      else
        counter
      end

    counter =
      if Map.has_key?(updates, :decremented_acquired) do
        PNCounter.decrement(counter, updates.client_id, updates.decremented_acquired)
      else
        counter
      end

    %{item | acquired_pn: counter}
  end

  defp update_acquired(_item, _updates) do
    raise "client_id is required in updates"
  end
end
