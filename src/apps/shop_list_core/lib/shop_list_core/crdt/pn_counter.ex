defmodule PNCounter do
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
    :p,         # map: positive increments per client %{client_id => count}
    :n          # map: negative decrements per client %{client_id => count}
  ]

  @doc """
  Creates a new PN-Counter with empty P and N counters.
  iex> counter = PNCounter.new()
  """
  def new do
    %__MODULE__{
      p: %{},
      n: %{}
    }
  end


  @doc """
  Increments the counter by the given amount or default 1 for a specific client.
  iex> counter = PNCounter.increment(counter, :client1, 5)
  """
  def increment(counter, client_id, amount \\ 1)

  def increment(%PNCounter{p: p} = counter, client_id, amount) when amount > 0 do
    new_p = Map.update(p, client_id, amount, &(&1 + amount))
    %{counter | p: new_p}
  end


  @doc """
  Decrements the counter by the given amount or default 1 for a specific client.
  iex> counter = PNCounter.decrement(counter, :client1, 3)
  """
  def decrement(counter, client_id, amount \\ 1)

  def decrement(%PNCounter{n: n} = counter, client_id, amount) when amount > 0 do
    new_n = Map.update(n, client_id, amount, &(&1 + amount))
    %{counter | n: new_n}
  end

  @doc """
  Returns the current value of the counter.
  The value is calculated as: sum(P) - sum(N).
  iex> PNCounter.value(counter)
  """
  def value(%PNCounter{p: p, n: n}) do
    p_sum = Enum.reduce(p, 0, fn {_client, count}, acc -> acc + count end)
    n_sum = Enum.reduce(n, 0, fn {_client, count}, acc -> acc + count end)
    p_sum - n_sum
  end


end
