defmodule ShoppingList.ItemCRDT do
  @moduledoc """
  Item with CRDT metadata for conflict resolution.
  """

  alias ShoppingList.LWWRegister
  # alias ShoppingList.PNCounter  #descomentar estes quando impleenntados
  # alias ShoppingList.EWFlag

  defstruct [
    :id,
    :name_lww,      # LWWRegister - contains name + timestamp
    :quantity_pn,   # PNCounter - contains quantity value
    :acquired_pn,   # PNCounter - contains acquired value
    :checked_ew     # EWFlag - contains checked value
  ]


  def new(name, timestamp, quantity \\ 1) do
    %__MODULE__{
      id: UUID.uuid4(),
      name_lww: LWWRegister.new(name, timestamp),
      quantity_pn: :placeholder_pn_counter,  # trocar quando tiver criado
      acquired_pn: :placeholder_pn_counter,  # ^
      checked_ew: :placeholder_ew_flag       # ^
    }
  end
end
