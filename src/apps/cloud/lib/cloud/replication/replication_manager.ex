defmodule Cloud.Replication.ReplicationManager do
  @moduledoc """
  Manages data replication across multiple nodes using quorum-based reads and writes.
  """

  use GenServer
  require Logger

  alias Cloud.HashRingManager
  alias Cloud.Replication.{Quorum, HintedHandoff}

  @replication_factor 3
  @write_quorum 2
  @read_quorum 2

  # Replication API ---------------------------------------------------------------------------

  @doc "Starts the ReplicationManager GenServer"
  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  @doc "Creates a new list on N replicas with W quorum"
  def create_list(server \\ __MODULE__, list_id, list) do
    GenServer.call(server, {:create_list, list_id, list}, 15_000)
  end

  @doc "Updates a list on N replicas with W quorum"
  def put(server \\ __MODULE__, list_id, list) do
    GenServer.call(server, {:put, list_id, list}, 15_000)
  end

  @doc "Reads a list from N replicas with R quorum"
  def get(server \\ __MODULE__, list_id) do
    GenServer.call(server, {:get, list_id}, 10_000)
  end

  @doc "Returns replication configuration"
  def config(server \\ __MODULE__) do
    GenServer.call(server, :config)
  end


  # Callbacks -------------------------------------------------------------------------------

  @impl true
  def init(_opts) do
    Logger.info("ReplicationManager started (N=#{@replication_factor}, W=#{@write_quorum}, R=#{@read_quorum})")
    {:ok, %{}}
  end


  @impl true
  def handle_call({:create_list, list_id, list}, _from, state) do
    target_nodes = HashRingManager.get_preference_list(list_id, @replication_factor)
    Logger.info("Creating list #{list_id} on nodes: #{inspect(target_nodes)}")

    results = Enum.map(target_nodes, fn node ->
      Task.async(fn ->
        try do
          case Cloud.Server.create_list(node, list_id, list) do
            {:ok, list} -> {node, :ok, list}
            {:error, reason} -> {node, :error, reason}
          end
        catch
          _kind, reason ->
            Logger.warning("Exception creating list on #{node}: #{inspect(reason)}")
            {node, :error, :exception}
        end
      end)
    end)
    |> Task.await_many(5_000)

    {successful, failed} = Enum.split_with(results, fn
      {_node, :ok, _list} -> true
      _ -> false
    end)

    Logger.info("Create result: #{length(successful)} successful, #{length(failed)} failed")


    if length(successful) >= @write_quorum do
      failed_nodes = Enum.map(failed, fn {node, :error, _} -> node end)
      if length(failed_nodes) > 0 do
        Logger.info("Storing hints for failed nodes: #{inspect(failed_nodes)}")
      end

      {_node, :ok, list} = List.first(successful)
      successful_nodes = Enum.map(successful, fn {n, :ok, _} -> n end)
      {:reply, {:ok, list, successful_nodes}, state}
    else
      Logger.error("Failed to achieve quorum for create_list: #{length(successful)}/#{@write_quorum}")
      {:reply, {:error, :quorum_not_reached}, state}
    end
  end


  @impl true
  def handle_call({:put, list_id, list}, _from, state) do
    target_nodes = HashRingManager.get_preference_list(list_id, @replication_factor)

    case Quorum.write(target_nodes, list_id, list, write_quorum: @write_quorum) do
      {:ok, successful_nodes, failed_nodes} ->
        if length(failed_nodes) > 0 do
          Logger.info("Storing hints for failed nodes: #{inspect(failed_nodes)}")
          Enum.each(failed_nodes, fn node ->
            HintedHandoff.store_hint(node, list_id, list)
          end)
        end
        {:reply, {:ok, successful_nodes}, state}

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end


  @impl true
  def handle_call({:get, list_id}, _from, state) do
    target_nodes = HashRingManager.get_preference_list(list_id, @replication_factor)

    case Quorum.read(target_nodes, list_id, read_quorum: @read_quorum) do
      {:ok, resolved_value} ->
        Task.start(fn -> read_repair(target_nodes, list_id, resolved_value) end)
        {:reply, {:ok, resolved_value}, state}

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end


  @impl true
  def handle_call(:config, _from, state) do
    config = %{
      replication_factor: @replication_factor,
      write_quorum: @write_quorum,
      read_quorum: @read_quorum
    }
    {:reply, config, state}
  end


  defp read_repair(nodes, list_id, canonical_value) do
    Logger.debug("Performing read repair for #{list_id}")

    Enum.each(nodes, fn node ->
      try do
        case Cloud.Server.get(node, list_id) do
          {:ok, node_value} ->
            if needs_repair?(node_value, canonical_value) do
              Logger.debug("Repairing node #{node} for list #{list_id}")
              Cloud.Server.replicate(node, list_id, canonical_value, :read_repair)
            end
          _ -> :ok
        end
      catch
        _kind, _reason -> :ok
      end
    end)
  end

  defp needs_repair?(node_value, canonical_value) do
    node_value.name_lww.timestamp != canonical_value.name_lww.timestamp
  end
end
