defmodule ShopListCore.ItemCRDT do
  @moduledoc """
  Item with CRDT metadata for conflict resolution.
  """

  alias ShopListCore.LWWRegister
  alias ShopListCore.PNCounter
  # alias ShopListCore.EWFlag     #descomentar estes quando impleenntados

  defstruct [
    :id,
    :name_lww,      # LWWRegister - contains name + timestamp
    :quantity_pn,   # PNCounter - contains quantity value
    :acquired_pn,   # PNCounter - contains acquired value
    :checked_ew     # EWFlag - contains checked value
  ]


  def new(name, timestamp, client_id, quantity \\ 1) do
    %__MODULE__{
      id: UUID.uuid4(),
      name_lww: LWWRegister.new(name, timestamp),
      quantity_pn: PNCounter.new() |> PNCounter.increment(client_id, quantity),
      acquired_pn: PNCounter.new(),
      checked_ew: :placeholder_ew_flag       # trocar quando tiver criado
    }
  end
end
