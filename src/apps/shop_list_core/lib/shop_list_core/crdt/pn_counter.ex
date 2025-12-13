defmodule ShopListCore.PNCounter do
  @moduledoc """
  Positive-Negative Counter CRDT implementation.
  It uses two G-Counters: one for increments (P) and one for decrements (N).
  """

  @type client_id :: any()
  @type t :: %__MODULE__{
    p: map(),               # map: %{client_id => count}
    n: map(),               # map: %{client_id => count}
    floor: integer() | nil
  }

  defstruct [
    :p,
    :n,
    floor: nil
  ]

  @doc "Creates a new PN-Counter with empty P and N counters and optional floor."
  def new(opts \\ []) do
    %__MODULE__{
      p: %{},
      n: %{},
      floor: Keyword.get(opts, :floor, nil)
    }
  end

  @doc "Increments the counter by the given amount for a specific client."
  def increment(%__MODULE__{p: p} = counter, client_id, amount) when amount > 0 do
    new_p = Map.update(p, client_id, amount, &(&1 + amount))
    %{counter | p: new_p}
  end

  def increment(counter, client_id) do
    increment(counter, client_id, 1)
  end

  @doc "Decrements the counter by the given amount for a specific client."
  def decrement(%__MODULE__{n: n} = counter, client_id, amount) when amount > 0 do
    new_n = Map.update(n, client_id, amount, &(&1 + amount))
    %{counter | n: new_n}
  end

  def decrement(counter, client_id) do
    decrement(counter, client_id, 1)
  end

  @doc "Returns the current value of the counter, calculated by sum(P) - sum(N)."
  def value(%__MODULE__{} = counter) do
    floor = Map.get(counter, :floor, nil)
    p = Map.get(counter, :p, %{})
    n = Map.get(counter, :n, %{})

    p_sum = Enum.reduce(p, 0, fn {_client, count}, acc -> acc + count end)
    n_sum = Enum.reduce(n, 0, fn {_client, count}, acc -> acc + count end)
    raw_value = p_sum - n_sum

    case floor do
      nil -> raw_value
      min_value -> max(raw_value, min_value)
    end
  end

  @doc "Merges two PN-Counters by taking the maximum value for each client."
  def merge(%__MODULE__{} = c1, %__MODULE__{} = c2) do
    p1 = Map.get(c1, :p, %{})
    n1 = Map.get(c1, :n, %{})
    f1 = Map.get(c1, :floor, nil)

    p2 = Map.get(c2, :p, %{})
    n2 = Map.get(c2, :n, %{})
    f2 = Map.get(c2, :floor, nil)

    merged_p = merge_gcounters(p1, p2)
    merged_n = merge_gcounters(n1, n2)

    merged_floor = case {f1, f2} do
      {nil, nil} -> nil
      {nil, f} -> f
      {f, nil} -> f
      {f1, f2} -> max(f1, f2)
    end

    %__MODULE__{
      p: merged_p,
      n: merged_n,
      floor: merged_floor
    }
  end

  defp merge_gcounters(g1, g2) do
    Map.merge(g1, g2, fn _client, v1, v2 -> max(v1, v2) end)
  end
end
