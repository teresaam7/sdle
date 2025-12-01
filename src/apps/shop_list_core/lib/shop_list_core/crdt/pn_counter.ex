defmodule ShopListCore.PNCounter do
  @moduledoc """
  Positive-Negative Counter CRDT implementation.
  It uses two G-Counters: one for increments (P) and one for decrements (N).
  """

  @type client_id :: any()     # unique identifier of user
  @type t :: %__MODULE__{
    p: map(),
    n: map()
  }

  defstruct [
    :p,         # map: num of increments per client %{client_id => count}
    :n          # map: num of decrements per client %{client_id => count}
  ]

  @doc """
  Creates a new PN-Counter with empty P and N counters.
  iex> counter = ShopListCore.PNCounter.new()
  """
  def new do
    %__MODULE__{
      p: %{},
      n: %{}
    }
  end


  @doc """
  Increments the counter by the given amount or default 1 for a specific client.
  iex> counter = ShopListCore.PNCounter.increment(counter, :client1, 5)
  """
  def increment(counter, client_id, amount \\ 1)

  def increment(%__MODULE__{p: p} = counter, client_id, amount) when amount > 0 do
    new_p = Map.update(p, client_id, amount, &(&1 + amount))
    %{counter | p: new_p}
  end


  @doc """
  Decrements the counter by the given amount or default 1 for a specific client.
  iex> counter = ShopListCore.PNCounter.decrement(counter, :client1, 3)
  """
  def decrement(counter, client_id, amount \\ 1)

  def decrement(%__MODULE__{n: n} = counter, client_id, amount) when amount > 0 do
    new_n = Map.update(n, client_id, amount, &(&1 + amount))
    %{counter | n: new_n}
  end

  @doc """
  Returns the current value of the counter.
  The value is calculated as: sum(P) - sum(N).
  iex> ShopListCore.PNCounter.value(counter)
  """
  def value(%__MODULE__{p: p, n: n}) do
    p_sum = Enum.reduce(p, 0, fn {_client, count}, acc -> acc + count end)
    n_sum = Enum.reduce(n, 0, fn {_client, count}, acc -> acc + count end)
    p_sum - n_sum
  end


  @doc """
  Merges two PN-Counters by taking the maximum value for each client.
  iex> c1 = ShopListCore.PNCounter.new() |> ShopListCore.PNCounter.increment(:device1, 2)
  iex> c2 = c1 |> ShopListCore.PNCounter.increment(:device1, 3)
  iex> merged = ShopListCore.PNCounter.merge(c1, c2)
  iex> ShopListCore.PNCounter.value(merged)
  """
  def merge(%__MODULE__{p: p1, n: n1}, %__MODULE__{p: p2, n: n2}) do
    merged_p = merge_gcounters(p1, p2)
    merged_n = merge_gcounters(n1, n2)

    %__MODULE__{
      p: merged_p,
      n: merged_n
    }
  end

  # Helper function to merge two G-Counters
  defp merge_gcounters(g1, g2) do
    Map.merge(g1, g2, fn _client, v1, v2 -> max(v1, v2) end)    # map1, map2, func(key, v1, v2) - search same key for both maps
  end
end
