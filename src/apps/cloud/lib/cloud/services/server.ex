defmodule Cloud.Server do
  @moduledoc """
  Server that stores shopping lists using a hash ring for distribution and replication.
  Supports quorum-based replication through ReplicationManager.
  """

  use GenServer
  require Logger

  alias ShopListCore.List
  alias ShopListCore.Storage

  defstruct [:id, :port, :cache, :db, :status]

  # Server API -------------------------------------------------------------------------------

  @doc "Starts a Server GenServer"
  def start_link(opts) do
    id = Keyword.fetch!(opts, :id)
    GenServer.start_link(__MODULE__, opts, name: via(id))
  end

  defp via(id), do: {:via, Registry, {Server.Registry, id}}

  @doc "Creates a new list on this server"
  def create_list(server_id, list_id, list) do
    GenServer.call(via(server_id), {:create_list, list_id, list}, 10_000)
  end

  @doc "Updates a list using CRDT merge"
  def put(server_id, list_id, list) do
    GenServer.call(via(server_id), {:put, list_id, list}, 10_000)
  end

  @doc "Retrieves a list from storage"
  def get(server_id, list_id) do
    GenServer.call(via(server_id), {:get, list_id}, 5_000)
  end

  @doc "Receives replicated data from another server"
  def replicate(server_id, list_id, shopping_list, from_server) do
    GenServer.cast(via(server_id), {:replicate, list_id, shopping_list, from_server})
  end

  @doc "Returns server statistics"
  def stats(server_id) do
    GenServer.call(via(server_id), :stats, 5_000)
  end

  @doc "Marks server as leaving (prevents new writes, allows reads)"
  def mark_leaving(server_id) do
    GenServer.call(via(server_id), :mark_leaving, 5_000)
  end

  @doc "Returns all lists stored on this server"
  def get_all_lists(server_id) do
    GenServer.call(via(server_id), :get_all_lists, 10_000)
  end


  # Callbacks -------------------------------------------------------------------------------

  @impl true
  def init(opts) do
    id = Keyword.fetch!(opts, :id)
    port = Keyword.fetch!(opts, :port)

    # Setup storage
    cache = :ets.new(:storage, [:set, :protected, read_concurrency: true])

    db_path = "data/server_#{id}"
    File.mkdir_p!(db_path)
    {:ok, db} = CubDB.start_link(data_dir: db_path)

    state = %__MODULE__{
      id: id,
      port: port,
      cache: cache,
      db: db,
      status: :active
    }

    # Load from disk
    Storage.load_all(state.cache, state.db)

    Logger.info("Server #{id} started at port #{port}")
    {:ok, state}
  end


  @impl true
  def handle_call({:create_list, list_id, list}, _from, state) do
    case state.status do
      :joining ->
        {:reply, {:error, :joining}, state}

      :leaving ->
        {:reply, {:error, :leaving}, state}

      :active ->
        case Storage.get(state.cache, state.db, list_id) do
          {:ok, _existing} ->
            {:reply, {:error, :already_exists}, state}

          {:error, :not_found} ->
            Storage.put(state.cache, state.db, list_id, list)

            Logger.info("#{state.id}: CREATE '#{list_id}'")
            {:reply, {:ok, list}, state}
        end

      _ ->
        {:reply, {:error, state.status}, state}
    end
  end


  @impl true
  def handle_call({:put, list_id, other_list}, _from, state) do
    case state.status do
      :joining ->
        {:reply, {:error, :joining}, state}

      :leaving ->
        {:reply, {:error, :leaving}, state}

      :active ->
        case Storage.get(state.cache, state.db, list_id) do
          {:ok, server_list} ->
            new_list = List.merge(server_list, other_list)
            Storage.put(state.cache, state.db, list_id, new_list)

            Logger.info("#{state.id}: PUT '#{list_id}'")
            {:reply, {:ok, state.id, new_list}, state}

          {:error, :not_found} ->
            {:reply, {:error, :not_found}, state}
        end

      _ ->
        {:reply, {:error, state.status}, state}
    end
  end


  @impl true
  def handle_call({:get, list_id}, _from, state) do
    result = case Storage.get(state.cache, state.db, list_id) do
        {:ok, shopping_list} ->
          Logger.debug("#{state.id}: GET '#{list_id}' → found")
          {:ok, shopping_list}

        {:error, :not_found} ->
          Logger.debug("#{state.id}: GET '#{list_id}' → not found")
          {:error, :not_found}
      end

    {:reply, result, state}
  end

  @impl true
  def handle_call(:stats, _from, state) do
    count = Storage.count_lists(state.db)

    stats = %{
      id: state.id,
      status: state.status,
      list_count: count
    }

    {:reply, stats, state}
  end


  @impl true
  def handle_cast({:replicate, list_id, shopping_list, from_server}, state) do
    Storage.put(state.cache, state.db, list_id, shopping_list)

    source = if from_server == :anti_entropy, do: "anti-entropy", else: from_server
    Logger.info("#{state.id}: REPLICA '#{list_id}' (from #{source})")
    {:noreply, state}
  end

  @impl true
  def handle_call(:mark_leaving, _from, state) do
    Logger.info("#{state.id}: Marked as LEAVING (read-only mode)")
    {:reply, :ok, %{state | status: :leaving}}
  end

  @impl true
  def handle_call(:get_all_lists, _from, state) do
    lists = Storage.get_all(state.cache, state.db)
    {:reply, {:ok, lists}, state}
  end


  @impl true
  def terminate(reason, state) do
    Logger.info("#{state.id}: Terminated (#{inspect(reason)})")
    CubDB.stop(state.db)
    :ets.delete(state.cache)
    :ok
  end
end
