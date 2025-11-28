defmodule PNCounter do
  @moduledoc """
  Positive-Negative Counter CRDT implementation.
  It uses two G-Counters: one for increments (P) and one for decrements (N).
  Each PNCounter instance is bound to a specific actor_id (device/user).
  """

  @type actor_id :: any()
  @type t :: %__MODULE__{
    actor_id: actor_id(),
    p: map(),
    n: map()
  }

  defstruct [
    :actor_id,  # unique identifier of device/user
    :p,         # map: positive increments per actor %{actor_id => count}
    :n          # map: negative decrements per actor %{actor_id => count}
  ]

  @doc """
  Creates a new PN-Counter bound to a specific actor_id.
  iex> PNCounter.new(:device_123)
  """
  def new(actor_id) do
    %__MODULE__{
      actor_id: actor_id,
      p: %{},
      n: %{}
    }
  end


  @doc """
  Increments the counter by the given amount or default 1.
  iex> counter = PNCounter.increment(counter, 5)
  """
  def increment(counter, amount \\ 1)

  def increment(%PNCounter{} = counter, amount) when amount > 0 do
    new_p = Map.update(counter.p, counter.actor_id, amount, &(&1 + amount))   # (map, key, initial value, new value)
    %{counter | p: new_p}   # Update map with uodate just on p
  end


  @doc """
  Decrements the counter by the given amount or default 1.
  iex> counter = PNCounter.decrement(counter, 3)
  """
  def decrement(counter, amount \\ 1)

  def decrement(%PNCounter{} = counter, amount) when amount > 0 do
    new_n = Map.update(counter.n, counter.actor_id, amount, &(&1 + amount))
    %{counter | n: new_n}
  end

  @doc """
  Returns the current value of the counter.
  The value is calculated as: sum(P) - sum(N).
  iex> PNCounter.value(counter)
  """
  def value(%__MODULE__{p: p, n: n}) do
    p_sum = Enum.reduce(p, 0, fn {_actor, count}, acc -> acc + count end)
    n_sum = Enum.reduce(n, 0, fn {_actor, count}, acc -> acc + count end)
    p_sum - n_sum
  end


end
