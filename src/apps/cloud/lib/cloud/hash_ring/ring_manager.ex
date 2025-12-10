
defmodule Cloud.HashRingManager do
  @moduledoc """
  Hash Ring Manager for consistent hashing and server management.
  """

  use GenServer
  require Logger

  alias Cloud.HashRing


  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def get_primary(list_id) do
    GenServer.call(__MODULE__, {:get_primary, list_id})
  end

  def get_preference_list(list_id, n \\ 3) do
    GenServer.call(__MODULE__, {:get_preference_list, list_id, n})
  end

  def add_server(server_id) do
    GenServer.call(__MODULE__, {:add_server, server_id})
  end

  def remove_server(server_id) do
    GenServer.call(__MODULE__, {:remove_server, server_id})
  end

  def stats do
    GenServer.call(__MODULE__, :stats)
  end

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

      Logger.info(" HashRingManager: Server #{server_id} added")
      Logger.info("   Affected servers: #{inspect(affected)}")

      {:reply, {:ok, affected}, new_ring}
    end
  end

  @impl true
  def handle_call({:remove_server, server_id}, _from, ring) do
    {new_ring, removed, successors} = HashRing.remove_server(ring, server_id)

    Logger.info(" HashRingManager: Server #{removed} removed")
    Logger.info("   Transferred data to: #{inspect(successors)}")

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
end
