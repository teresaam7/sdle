defmodule Cloud.Proxy do
  @moduledoc """
  Proxy server that routes requests to storage nodes.
  - Knows the hash ring (read-only, via HashRingManager)
  - Calls Quorum directly for replication
  - Does NOT participate in gossip
  """

  use GenServer
  require Logger

  alias Cloud.HashRingManager
  alias Cloud.Replication.{Quorum, HintedHandoff}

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

  def get(proxy_id, list_id) do
    GenServer.call(via(proxy_id), {:get, list_id}, 15_000)
  end

  def stats(proxy_id) do
    GenServer.call(via(proxy_id), :stats)
  end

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

    # Consulta hash ring para determinar nós
    nodes = HashRingManager.get_preference_list(list_id, 3)

    # Chama Quorum diretamente
    case Quorum.write(nodes, list_id, {:create_list, metadata}) do
      {:ok, successful, failed} ->
        store_hints(failed, list_id, {:create_list, metadata})
        {:reply, {:ok, metadata, successful}, update_stats(state, :create, :success)}

      {:error, reason} ->
        {:reply, {:error, reason}, update_stats(state, :create, :failure)}
    end
  end

  @impl true
  def handle_call({:put, list_id, operation}, _from, state) do
    Logger.debug("[Proxy #{state.proxy_id}] PUT list #{list_id}")

    nodes = HashRingManager.get_preference_list(list_id, 3)

    case Quorum.write(nodes, list_id, operation) do
      {:ok, successful, failed} ->
        store_hints(failed, list_id, operation)
        {:reply, {:ok, successful}, update_stats(state, :put, :success)}

      {:error, reason} ->
        {:reply, {:error, reason}, update_stats(state, :put, :failure)}
    end
  end

  @impl true
  def handle_call({:get, list_id}, _from, state) do
    Logger.debug("[Proxy #{state.proxy_id}] GET list #{list_id}")

    nodes = HashRingManager.get_preference_list(list_id, 3)

    case Quorum.read(nodes, list_id) do
      {:ok, value} ->
        {:reply, {:ok, value}, update_stats(state, :get, :success)}

      {:error, reason} ->
        {:reply, {:error, reason}, update_stats(state, :get, :failure)}
    end
  end

  @impl true
  def handle_call(:stats, _from, state) do
    stats = Map.put(state.stats, :proxy_id, state.proxy_id)
    {:reply, stats, state}
  end

  # Privadas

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

  defp update_stats(state, operation_type, result) do
    stats =
      state.stats
      |> Map.update!(:total_requests, &(&1 + 1))
      |> update_operation_count(operation_type)
      |> update_result_count(result)

    %{state | stats: stats}
  end

  defp update_operation_count(stats, :create), do: Map.update!(stats, :create_count, &(&1 + 1))
  defp update_operation_count(stats, :put), do: Map.update!(stats, :put_count, &(&1 + 1))
  defp update_operation_count(stats, :get), do: Map.update!(stats, :get_count, &(&1 + 1))

  defp update_result_count(stats, :success), do: Map.update!(stats, :successful_requests, &(&1 + 1))
  defp update_result_count(stats, :failure), do: Map.update!(stats, :failed_requests, &(&1 + 1))

  defp store_hints([], _list_id, _operation), do: :ok
  defp store_hints(failed_nodes, list_id, operation) do
    Enum.each(failed_nodes, fn
      node when is_atom(node) -> HintedHandoff.store_hint(node, list_id, operation)
      _ -> :ok
    end)
  end
end
