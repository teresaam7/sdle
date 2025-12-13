defmodule ShopListCore.LWWRegister do
  @moduledoc """
  Last-Write-Wins Register CRDT.
  Stores a value with a timestamp and client_id for conflict resolution.
  """

  defstruct [
    :value,
    :timestamp,
    :client_id
  ]

  @doc "Creates a new LWW register with the given value, timestamp, and client_id."
  def new(value, timestamp, client_id) do
    %__MODULE__{
      value: value,
      timestamp: timestamp,
      client_id: client_id
    }
  end

  @doc "Returns the current value stored in the register."
  def get(%__MODULE__{value: value}), do: value


  @doc """
    Merges two registers by selecting the value with the highest timestamp,
    using the client_id as a tie-breaker when timestamps are equal.
  """
  def merge(%__MODULE__{} = reg1, %__MODULE__{} = reg2) do
    cond do
      reg1.timestamp > reg2.timestamp -> reg1
      reg1.timestamp < reg2.timestamp -> reg2
      reg1.client_id > reg2.client_id -> reg1       # Same timestamp -> use client_id
      true -> reg2
    end
  end
end
