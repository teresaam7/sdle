defmodule ShopListCore.LWWRegister do
  @moduledoc """
  Last-Write-Wins Register CRDT.
  Stores a value with a timestamp for conflict resolution.
  """

  defstruct [
    :value,
    :timestamp,
    :client_id
  ]

  def new(value, timestamp, client_id) do
    %__MODULE__{
      value: value,
      timestamp: timestamp,
      client_id: client_id
    }
  end

  def get(%__MODULE__{value: value}), do: value

  # Higher timestamp is going to win
  def merge(%__MODULE__{} = reg1, %__MODULE__{} = reg2) do
    cond do
      reg1.timestamp > reg2.timestamp -> reg1
      reg1.timestamp < reg2.timestamp -> reg2
      reg1.client_id > reg2.client_id -> reg1       # But same timestamp -> use client_id
      true -> reg2
    end
  end

end
