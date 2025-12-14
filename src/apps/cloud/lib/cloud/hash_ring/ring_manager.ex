defmodule Cloud.HashRingManager do
  @moduledoc """
  Hash Ring Manager for consistent hashing and server management.
  Handles graceful server addition and removal with data migration.
  """

  use GenServer
  require Logger

  alias Cloud.HashRing
  alias Cloud.Server

  @doc "Starts the HashRingManager GenServer"
  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc "Returns the primary node for a list_id"
  def get_primary(list_id) do
    GenServer.call(__MODULE__, {:get_primary, list_id})
  end

  @doc "Returns N preference nodes for a list_id"
  def get_preference_list(list_id, n \\ 3) do
    GenServer.call(__MODULE__, {:get_preference_list, list_id, n})
  end

  @doc "Adds a server to the ring"
  def add_server(server_id) do
    GenServer.call(__MODULE__, {:add_server, server_id}, 30_000)
  end

  @doc """
  Prepares a server for removal by transferring its data to successors.
  """
  def prepare_remove_server(server_id) do
    GenServer.call(__MODULE__, {:prepare_remove_server, server_id}, 60_000)
  end

  @doc """
  Removes a server from the ring (should be called after prepare_remove_server).
  """
  def remove_server(server_id) do
    GenServer.call(__MODULE__, {:remove_server, server_id}, 10_000)
  end

  @doc "Returns ring statistics"
  def stats do
    GenServer.call(__MODULE__, :stats)
  end

  @doc "Returns all servers in the ring"
  def get_servers do
    GenServer.call(__MODULE__, :get_servers)
  end


  @impl true
  def init(opts) do
    servers = Keyword.get(opts, :servers, [:server1, :server2, :server3, :server4, :server5])
    ring = HashRing.new(servers)

    Logger.info("HashRingManager: Ring created with #{length(servers)} servers")
    Logger.info("#{inspect(HashRing.stats(ring))}")

    {:ok, ring}
  end

  @impl true
  def handle_call({:get_primary, list_id}, _from, ring) do
    primary = HashRing.get_node(ring, list_id)
    {:reply, primary, ring}
  end

  @impl true
  def handle_call({:get_preference_list, list_id, n}, _from, ring) do
    preference = HashRing.get_preference_list(ring, list_id, n)
    {:reply, preference, ring}
  end

  @impl true
  def handle_call({:add_server, server_id}, _from, ring) do
    server_exists = Enum.any?(ring, fn {_hash, server} -> server == server_id end)

    if server_exists do
      Logger.debug("HashRingManager: Server #{server_id} already exists in ring, skipping")
      {:reply, {:ok, []}, ring}
    else
      {new_ring, affected} = HashRing.add_server(ring, server_id)

      Logger.info("HashRingManager: Server #{server_id} added")
      Logger.info("  Affected servers: #{inspect(affected)}")

      # Transfer data from affected servers to new server
      transfer_data_to_new_server(affected, server_id, new_ring)

      {:reply, {:ok, affected}, new_ring}
    end
  end

  @impl true
  def handle_call({:prepare_remove_server, server_id}, _from, ring) do
    Logger.info("HashRingManager: Preparing server #{server_id} for removal")

    {_temp_ring, _removed, successors} = HashRing.remove_server(ring, server_id)

    Logger.info("  Will transfer data to: #{inspect(successors)}")

    case Server.mark_leaving(server_id) do  # To prevent new writes
      :ok ->
        Logger.info("  Server #{server_id} marked as LEAVING")

        case Server.get_all_lists(server_id) do
          {:ok, lists} ->
            Logger.info("  Found #{length(lists)} lists to transfer")
            transferred = transfer_lists_to_successors(lists, successors, server_id)

            Logger.info("  Transfer complete: #{transferred} lists transferred")
            {:reply, {:ok, successors, transferred}, ring}

          {:error, reason} ->
            Logger.error("  Failed to get lists from #{server_id}: #{inspect(reason)}")
            {:reply, {:error, {:get_lists_failed, reason}}, ring}
        end

      {:error, reason} ->
        Logger.error("  Failed to mark server as leaving: #{inspect(reason)}")
        {:reply, {:error, {:mark_leaving_failed, reason}}, ring}
    end
  end

  @impl true
  def handle_call({:remove_server, server_id}, _from, ring) do
    {new_ring, removed, successors} = HashRing.remove_server(ring, server_id)

    Logger.info("HashRingManager: Server #{removed} removed from ring")
    Logger.info("  Successors were: #{inspect(successors)}")

    {:reply, {:ok, successors}, new_ring}
  end

  @impl true
  def handle_call(:stats, _from, ring) do
    stats = HashRing.stats(ring)
    {:reply, stats, ring}
  end

  @impl true
  def handle_call(:get_servers, _from, ring) do
    servers = HashRing.get_servers(ring)
    {:reply, servers, ring}
  end


  # Private functions
  defp transfer_lists_to_successors(lists, successors, source_server) do
    Enum.reduce(lists, 0, fn {list_id, list_data}, count ->
      success = Enum.reduce(successors, true, fn successor, acc ->
        try do
          Server.replicate(successor, list_id, list_data, source_server)
          Logger.debug("  Transferred #{list_id} to #{successor}")
          acc
        catch
          kind, reason ->
            Logger.warning("  Failed to transfer #{list_id} to #{successor}: #{kind} #{inspect(reason)}")
            false
        end
      end)

      if success, do: count + 1, else: count
    end)
  end

  
  defp transfer_data_to_new_server(affected_servers, new_server, new_ring) do
    Logger.info("Transferring data to new server #{new_server}")

    Enum.each(affected_servers, fn affected_server ->
      case Server.get_all_lists(affected_server) do
        {:ok, lists} ->
          migrated = Enum.reduce(lists, 0, fn {list_id, list_data}, count ->
            preference_list = HashRing.get_preference_list(new_ring, list_id, 3)

            if new_server in preference_list do
              try do
                Server.replicate(new_server, list_id, list_data, affected_server)
                Logger.debug("  Migrated #{list_id} from #{affected_server} to #{new_server}")
                count + 1
              catch
                kind, reason ->
                  Logger.warning("  Failed to migrate #{list_id}: #{kind} #{inspect(reason)}")
                  count
              end
            else
              count
            end
          end)

          Logger.info("  Migrated #{migrated} lists from #{affected_server}")

        {:error, reason} ->
          Logger.error("  Failed to get lists from #{affected_server}: #{inspect(reason)}")
      end
    end)
  end
end
