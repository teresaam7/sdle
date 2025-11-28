defmodule ShoppingList.LWWRegister do
  @moduledoc """
  Last-Write-Wins Register CRDT.
  Stores a value with a timestamp for conflict resolution.
  """

  defstruct [
    :value,
    :timestamp
  ]

  def new(value, timestamp) do
    %__MODULE__{
      value: value,
      timestamp: timestamp
    }
  end

  def get(%__MODULE__{value: value}), do: value
  
end
