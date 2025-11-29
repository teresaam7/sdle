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

  #higher timestamp is going to win
  def merge(%__MODULE__{timestamp: ts1} = reg1, %__MODULE__{timestamp: ts2} = reg2) do
    if ts1 >= ts2, do: reg1, else: reg2
  end

end
