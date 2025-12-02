defmodule Cloud.Proxy do
  @moduledoc """
  Proxy server that routes requests to storage nodes.
  - Each proxy knows the hash ring (read-only)
  - Uses ReplicationManager to coordinate quorum operations
  - Maintains 3 independent instances for high availability
  """

  use GenServer
  require Logger

  alias Cloud.Replication.ReplicationManager

  defstruct [:proxy_id, :stats]

  def start_link(opts) do
    proxy_id = Keyword.fetch!(opts, :proxy_id)
    name = Keyword.get(opts, :name, via(proxy_id))
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  defp via(proxy_id), do: {:via, Registry, {Cloud.Proxy.Registry, proxy_id}}

  def create_list(proxy_id, list_id, metadata) do
    GenServer.call(via(proxy_id), {:create_list, list_id, metadata}, 20_000)
  end


  def put(proxy_id, list_id, operation) do
    GenServer.call(via(proxy_id), {:put, list_id, operation}, 20_000)
  end

  @doc """
  Performs a GET operation through the proxy.
  """
  def get(proxy_id, list_id) do
    GenServer.call(via(proxy_id), {:get, list_id}, 15_000)
  end

  @doc """
  Returns proxy statistics.
  """
  def stats(proxy_id) do
    GenServer.call(via(proxy_id), :stats)
  end

  # Server Callbacks

  @impl true
  def init(opts) do
    proxy_id = Keyword.fetch!(opts, :proxy_id)

    state = %__MODULE__{
      proxy_id: proxy_id,
      stats: init_stats()
    }

    Logger.info("Proxy #{proxy_id} started (read-only hash ring mode)")

    {:ok, state}
  end

  @impl true
  def handle_call({:create_list, list_id, metadata}, _from, state) do
    Logger.info("[Proxy #{state.proxy_id}] CREATE list #{list_id}")

    result = ReplicationManager.create_list(list_id, metadata)
    new_stats = update_stats(state.stats, :create, result)

    {:reply, result, %{state | stats: new_stats}}
  end

  @impl true
  def handle_call({:put, list_id, operation}, _from, state) do
    Logger.debug("[Proxy #{state.proxy_id}] PUT list #{list_id}")

    result = ReplicationManager.put(list_id, operation)
    new_stats = update_stats(state.stats, :put, result)

    {:reply, result, %{state | stats: new_stats}}
  end

  @impl true
  def handle_call({:get, list_id}, _from, state) do
    Logger.debug("[Proxy #{state.proxy_id}] GET list #{list_id}")

    result = ReplicationManager.get(list_id)
    new_stats = update_stats(state.stats, :get, result)

    {:reply, result, %{state | stats: new_stats}}
  end

  @impl true
  def handle_call(:stats, _from, state) do
    stats = Map.put(state.stats, :proxy_id, state.proxy_id)
    {:reply, stats, state}
  end


  defp init_stats do
    %{
      total_requests: 0,
      successful_requests: 0,
      failed_requests: 0,
      create_count: 0,
      put_count: 0,
      get_count: 0
    }
  end

  defp update_stats(stats, operation_type, result) do
    stats
    |> Map.update!(:total_requests, &(&1 + 1))
    |> update_operation_count(operation_type)
    |> update_result_count(result)
  end

  defp update_operation_count(stats, :create), do: Map.update!(stats, :create_count, &(&1 + 1))
  defp update_operation_count(stats, :put), do: Map.update!(stats, :put_count, &(&1 + 1))
  defp update_operation_count(stats, :get), do: Map.update!(stats, :get_count, &(&1 + 1))

  defp update_result_count(stats, {:ok, _}), do: Map.update!(stats, :successful_requests, &(&1 + 1))
  defp update_result_count(stats, {:ok, _, _}), do: Map.update!(stats, :successful_requests, &(&1 + 1))
  defp update_result_count(stats, {:error, _}), do: Map.update!(stats, :failed_requests, &(&1 + 1))
  defp update_result_count(stats, {:error, _, _}), do: Map.update!(stats, :failed_requests, &(&1 + 1))
  defp update_result_count(stats, _), do: stats
end
