defmodule Cloud.Server do
  @moduledoc """
  Server that stores shopping lists using a hash ring for distribution and replication.
  Supports quorum-based replication through ReplicationManager.
  """

  use GenServer
  require Logger

  alias ShopListCore.List
  alias Cloud.ServerStorage

  defstruct [:id, :port, :cache, :db, :status]

  # Server API -------------------------------------------------------------------------------
  def start_link(opts) do
    id = Keyword.fetch!(opts, :id)
    GenServer.start_link(__MODULE__, opts, name: via(id))
  end

  defp via(id), do: {:via, Registry, {Server.Registry, id}}

  def create_list(server_id, list_id, metadata) do
    GenServer.call(via(server_id), {:create_list, list_id, metadata}, 10_000)
  end

  def put(server_id, list_id, operation) do
    GenServer.call(via(server_id), {:put, list_id, operation}, 10_000)
  end

  def get(server_id, list_id) do
    GenServer.call(via(server_id), {:get, list_id}, 5_000)
  end

  def replicate(server_id, list_id, shopping_list, from_server) do
    GenServer.cast(via(server_id), {:replicate, list_id, shopping_list, from_server})
  end

  def stats(server_id) do
    GenServer.call(via(server_id), :stats, 5_000)
  end

  
  # Server Callbacks --------------------------------------------------------------------------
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

    Logger.info("Server #{id} started at port #{port}")
    {:ok, state}
  end


  @impl true
  def handle_call({:create_list, list_id, metadata}, _from, state) do
    case state.status do
      :joining ->
        {:reply, {:error, :joining}, state}

      :leaving ->
        {:reply, {:error, :leaving}, state}

      :active ->
        case ServerStorage.get(state.cache, state.db, list_id) do
          {:ok, _existing} ->
            {:reply, {:error, :already_exists}, state}

          {:error, :not_found} ->
            new_list = List.new(list_id, metadata.name)
            ServerStorage.put(state.cache, state.db, list_id, new_list)

            Logger.info("#{state.id}: CREATE '#{list_id}'")
            {:reply, {:ok, new_list}, state}
        end

      _ ->
        {:reply, {:error, state.status}, state}
    end
  end


  @impl true
  def handle_call({:put, list_id, operation}, _from, state) do
    case state.status do
      :joining ->
        {:reply, {:error, :joining}, state}

      :leaving ->
        {:reply, {:error, :leaving}, state}

      :active ->
        case ServerStorage.get(state.cache, state.db, list_id) do
          {:ok, list_crdt} ->
            new_list = apply_operation(list_crdt, operation, state.id)
            ServerStorage.put(state.cache, state.db, list_id, new_list)

            Logger.info("#{state.id}: PUT '#{list_id}' (op: #{inspect(operation)})")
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
    result = case ServerStorage.get(state.cache, state.db, list_id) do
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
    count = ServerStorage.count_lists(state.db)

    stats = %{
      id: state.id,
      status: state.status,
      list_count: count
    }

    {:reply, stats, state}
  end


  @impl true
  def handle_cast({:replicate, list_id, shopping_list, from_server}, state) do
    ServerStorage.put(state.cache, state.db, list_id, shopping_list)

    source = if from_server == :anti_entropy, do: "anti-entropy", else: from_server
    Logger.info("#{state.id}: REPLICA '#{list_id}' (from #{source})")
    {:noreply, state}
  end


  @impl true
  def terminate(reason, state) do
    Logger.info("#{state.id}: Terminated (#{inspect(reason)})")
    CubDB.stop(state.db)
    :ets.delete(state.cache)
    :ok
  end


  defp apply_operation(list, operation, _replica_id) do
    case operation do
      {:full_list, new_list} ->
        new_list
      {:add_item, item_id, name, metadata} when is_binary(item_id) and is_binary(name) ->
        item_data = %{
          name: name,
          client_id: nil,
          quantity: Map.get(metadata, :quantity, 1),
          acquired: Map.get(metadata, :acquired, 0)
        }
        List.add_item(list, item_data)
      {:add_item, item_data} when is_map(item_data) ->
        List.add_item(list, item_data)
      {:remove_item, item_id} ->
        List.remove_item(list, item_id)
      {:update_item, item_id, item_data} ->
        List.update_item(list, item_id, item_data)
      {:update_list_name, metadata} ->
        List.update_name(list, metadata.new_name, 0)
      {:mark_item, item_id} ->
        List.update_item(list, item_id, %{})
      {:unmark_item, item_id} ->
        List.update_item(list, item_id, %{})
    end
  end
end
