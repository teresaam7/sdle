defmodule Cloud.Replication.AntiEntropy do
  @moduledoc """
  Background anti-entropy process that periodically synchronizes replicas.
  Compares data across nodes and repairs inconsistencies using CRDT merge.
  Every 1 mins.
  """

  use GenServer
  require Logger

  alias Cloud.{HashRingManager, Server}
  alias ShopListCore.List
  alias ShopListCore.Storage

  @sync_interval :timer.minutes(1)

  defstruct [
    :node_id,
    :last_sync,
    :stats
  ]


  # Anti-Entropy API -----------------------------------------------------------

  def start_link(opts) do
    node_id = Keyword.fetch!(opts, :node_id)
    GenServer.start_link(__MODULE__, opts, name: via(node_id))
  end

  defp via(node_id), do: {:via, Registry, {Cloud.Registry, {:anti_entropy, node_id}}}

  def stats(node_id) do
    GenServer.call(via(node_id), :stats)
  end

  def trigger_sync(node_id) do
    GenServer.cast(via(node_id), :trigger_sync)
  end

# Callbacks -------------------------------------------------------------------------------

  @impl true
  def init(opts) do
    node_id = Keyword.fetch!(opts, :node_id)

    state = %__MODULE__{
      node_id: node_id,
      last_sync: nil,
      stats: %{
        total_syncs: 0,
        lists_checked: 0,
        lists_repaired: 0,
        last_duration_ms: 0
      }
    }

    schedule_sync()
    Logger.info("AntiEntropy started for #{node_id}")
    {:ok, state}
  end

  @impl true
  def handle_cast(:trigger_sync, state) do
    new_state = perform_sync(state)
    {:noreply, new_state}
  end

  @impl true
  def handle_call(:stats, _from, state) do
    {:reply, state.stats, state}
  end

  @impl true
  def handle_info(:sync_tick, state) do
    new_state = perform_sync(state)
    schedule_sync()
    {:noreply, new_state}
  end

  defp perform_sync(state) do
    start_time = System.monotonic_time(:millisecond)
    Logger.info("[AntiEntropy #{state.node_id}] Starting sync cycle")

    list_ids = get_all_list_ids()

    {checked, repaired} = Enum.reduce(list_ids, {0, 0}, fn list_id, {checked_acc, repaired_acc} ->
      case sync_list(state.node_id, list_id) do
        {:ok, :repaired} -> {checked_acc + 1, repaired_acc + 1}
        {:ok, :consistent} -> {checked_acc + 1, repaired_acc}
        {:error, _reason} -> {checked_acc, repaired_acc}
      end
    end)

    duration = System.monotonic_time(:millisecond) - start_time

    Logger.info("[AntiEntropy #{state.node_id}] Sync complete: checked=#{checked}, repaired=#{repaired}, duration=#{duration}ms")

    new_stats = %{
      total_syncs: state.stats.total_syncs + 1,
      lists_checked: state.stats.lists_checked + checked,
      lists_repaired: state.stats.lists_repaired + repaired,
      last_duration_ms: duration
    }

    %{state | stats: new_stats, last_sync: DateTime.utc_now()}
  end

  defp get_all_list_ids() do
    servers = HashRingManager.get_servers()

    servers
    |> Enum.map(fn server_id ->
      try do
        case Registry.lookup(:"Elixir.Server.Registry", server_id) do
          [{pid, _}] ->
            state = :sys.get_state(pid)
            Storage.list_keys(state.db)

          [] ->
            Logger.debug("[AntiEntropy] Server #{server_id} not found in registry")
            []
        end
      catch
        _kind, _reason ->
          Logger.debug("[AntiEntropy] Error getting list IDs from #{server_id}")
          []
      end
    end)
    |> Enum.concat()
    |> Enum.uniq()
  end

  defp get_local_list_ids(node_id) do
    try do
      case Registry.lookup(:"Elixir.Server.Registry", node_id) do
        [{pid, _}] ->
          Logger.debug("[AntiEntropy] Found server #{node_id}, PID: #{inspect(pid)}")

          state = :sys.get_state(pid)
          keys = Storage.list_keys(state.db)
          Logger.debug("[AntiEntropy] Found #{length(keys)} list IDs: #{inspect(keys)}")

          keys

        [] ->
          Logger.warning("[AntiEntropy] Server #{node_id} not found in registry")
          []
      end
    catch
      kind, reason ->
        Logger.warning("[AntiEntropy] Error getting list IDs for #{node_id}: #{inspect({kind, reason})}")
        []
    end
  end

  defp sync_list(_node_id, list_id) do
    replicas = HashRingManager.get_preference_list(list_id, 3)

    versions = fetch_all_versions(replicas, list_id)

    if length(versions) < 2 do
      {:ok, :consistent}
    else
      if all_consistent?(versions) do
        {:ok, :consistent}
      else
        merged = merge_versions(versions)

        repair_replicas(replicas, list_id, merged)

        Logger.debug("[AntiEntropy] Repaired #{list_id} across #{inspect(replicas)}")
        {:ok, :repaired}
      end
    end
  rescue
    error ->
      Logger.warning("[AntiEntropy] Error syncing #{list_id}: #{inspect(error)}")
      {:error, error}
  end

  defp fetch_all_versions(replicas, list_id) do
    replicas
    |> Enum.map(fn replica ->
      try do
        case Server.get(replica, list_id) do
          {:ok, list} -> {replica, list}
          _ -> nil
        end
      catch
        _kind, _reason -> nil
      end
    end)
    |> Enum.reject(&is_nil/1)
  end

  defp all_consistent?(versions) do
    timestamps = Enum.map(versions, fn {_node, list} -> list.name_lww.timestamp end)
    length(Enum.uniq(timestamps)) == 1
  end

  defp merge_versions(versions) do
    versions
    |> Enum.map(fn {_node, list} -> list end)
  |> Enum.reduce(fn list, acc -> List.merge(acc, list) end)
  end

  defp repair_replicas(replicas, list_id, merged_list) do
    Enum.each(replicas, fn replica ->
      try do
        case Server.get(replica, list_id) do
          {:ok, _list} ->
            Server.replicate(replica, list_id, merged_list, :anti_entropy)
          {:error, :not_found} ->
            Server.replicate(replica, list_id, merged_list, :anti_entropy)
          _ ->
            Server.replicate(replica, list_id, merged_list, :anti_entropy)
        end
      catch
        _kind, _reason -> :ok
      end
    end)
  end

  defp schedule_sync do
    Process.send_after(self(), :sync_tick, @sync_interval)
  end
end
