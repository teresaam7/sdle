defmodule Cloud.Proxy do
  @moduledoc """
  Proxy server that routes requests to storage nodes.
  """

  use GenServer
  require Logger

  alias Cloud.Replication.ReplicationManager

  defstruct [:proxy_id, :stats]

  # Proxy API -------------------------------------------------------------------------------

  @doc "Starts a Proxy GenServer"
  def start_link(opts) do
    proxy_id = Keyword.fetch!(opts, :proxy_id)
    name = Keyword.get(opts, :name, via(proxy_id))
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  defp via(proxy_id), do: {:via, Registry, {Cloud.Proxy.Registry, proxy_id}}

  @doc "Routes create request through ReplicationManager"
  def create_list(proxy_id, list_id, list) do
    GenServer.call(via(proxy_id), {:create_list, list_id, list}, 20_000)
  end

  @doc "Routes put request through ReplicationManager"
  def put(proxy_id, list_id, list) do
    GenServer.call(via(proxy_id), {:put, list_id, list}, 20_000)
  end

  @doc "Routes get request through ReplicationManager"
  def get(proxy_id, list_id) do
    GenServer.call(via(proxy_id), {:get, list_id}, 15_000)
  end

  @doc "Returns proxy statistics"
  def stats(proxy_id) do
    GenServer.call(via(proxy_id), :stats)
  end


  # Callbacks -------------------------------------------------------------------------------

  @impl true
  def init(opts) do
    proxy_id = Keyword.fetch!(opts, :proxy_id)

    state = %__MODULE__{
      proxy_id: proxy_id,
      stats: %{
        total: 0,
        successful: 0,
        failed: 0
      }
    }

    Logger.info("Proxy #{proxy_id} started")
    {:ok, state}
  end


  @impl true
  def handle_call({:create_list, list_id, list}, _from, state) do
    Logger.info("[Proxy #{state.proxy_id}] CREATE list #{list_id}")

    result = ReplicationManager.create_list(list_id, list)

    {:reply, result, update_stats(state, result)}
  end


  @impl true
  def handle_call({:put, list_id, list}, _from, state) do
    Logger.debug("[Proxy #{state.proxy_id}] PUT list #{list_id}")

    result = ReplicationManager.put(list_id, list)

    {:reply, result, update_stats(state, result)}
  end


  @impl true
  def handle_call({:get, list_id}, _from, state) do
    Logger.debug("[Proxy #{state.proxy_id}] GET list #{list_id}")

    result = ReplicationManager.get(list_id)

    {:reply, result, update_stats(state, result)}
  end


  @impl true
  def handle_call(:stats, _from, state) do
    {:reply, Map.put(state.stats, :proxy_id, state.proxy_id), state}
  end


  defp update_stats(state, result) do
    new_stats =
      state.stats
      |> Map.update!(:total, &(&1 + 1))
      |> Map.update!(status_key(result), &(&1 + 1))

    %{state | stats: new_stats}
  end

  defp status_key({:ok, _}), do: :successful
  defp status_key({:ok, _, _}), do: :successful
  defp status_key(_), do: :failed
end
