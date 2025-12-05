defmodule ShopListCore.ItemCRDT do
  @moduledoc """
  Item with CRDT metadata for conflict resolution.
  """

  alias ShopListCore.LWWRegister
  alias ShopListCore.PNCounter
   alias ShopListCore.EWFlag

  defstruct [
    :id,
    :name_lww,      # LWWRegister - contains name + timestamp
    :quantity_pn,   # PNCounter - contains quantity value
    :acquired_pn,   # PNCounter - contains acquired value
    :checked_ew     # EWFlag - contains checked value
  ]


  def new(name, quantity, client_id, id \\ nil) do
    %__MODULE__{
      id: id || UUID.uuid4(), 
      name_lww: LWWRegister.new(name, 0),
      quantity_pn: PNCounter.new() |> PNCounter.increment(client_id, quantity),
      acquired_pn: PNCounter.new(),
      checked_ew: EWFlag.new()
    }
  end


  def update(item, item_data) do
    item
    |> update_name(item_data)
    |> update_quantity(item_data)
    |> update_acquired(item_data)
    |> update_checked(item_data)
  end


  defp update_name(item, updates) do
    if Map.has_key?(updates, :item_name) do
      %{item |
        name_lww: LWWRegister.new(updates.item_name, item.name_lww.timestamp + 1)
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


  defp update_checked(item, %{client_id: client_id} = updates) do
    flag = item.checked_ew

    flag =
      cond do
        Map.has_key?(updates, :enable_checked) and updates.enable_checked ->
          timestamp = System.system_time(:millisecond)
          EWFlag.enable(flag, client_id, timestamp)

        Map.has_key?(updates, :disable_checked) and updates.disable_checked ->
          timestamp = System.system_time(:millisecond)
          EWFlag.disable(flag, client_id, timestamp)

        true ->
          flag
      end

    %{item | checked_ew: flag}
  end

  defp update_checked(item, _updates) do
    item
  end

end
