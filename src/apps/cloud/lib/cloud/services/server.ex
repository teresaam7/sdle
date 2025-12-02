defmodule Cloud.Server do
  @moduledoc """
  Server that stores shopping lists using a hash ring for distribution and replication.
  """

  use GenServer
  require Logger

  alias ShopListCore.ListCRDT
  alias Cloud.ServerStorage

  defstruct [:id, :port, :cache, :db, :status]

  # {:ok, pid1} = Cloud.Server.start_link(id: :server1, port: 5001)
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


  # server callbacks
  @impl true
  def init(opts) do
    id = Keyword.fetch!(opts, :id)
    port = Keyword.fetch!(opts, :port)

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
        primary = Cloud.HashRingManager.get_primary(list_id)

        if primary == state.id do
          case ServerStorage.get(state.cache, state.db, list_id) do
            {:ok, _existing} ->
              {:reply, {:error, :already_exists}, state}

            {:error, :not_found} ->
              new_list = ListCRDT.new(list_id, metadata.name, state.id)

              ServerStorage.put(state.cache, state.db, list_id, new_list)

              [_me | replicas] = Cloud.HashRingManager.get_preference_list(list_id, 3)

              Enum.each(replicas, fn replica ->
                Task.start(fn -> replicate(replica, list_id, new_list, state.id) end)
              end)

              Logger.info("#{state.id}: CREATE '#{list_id}' → replicas: #{inspect(replicas)}")
              {:reply, {:ok, new_list}, state}
          end
        else
          {:reply, {:error, :wrong_server, primary}, state}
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
        primary = Cloud.HashRingManager.get_primary(list_id)

        if primary == state.id do
          # primary: write and replicate
          case ServerStorage.get(state.cache, state.db, list_id) do
            {:ok, list_crdt} ->
              new_list = apply_operation(list_crdt, operation, state.id)

              ServerStorage.put(state.cache, state.db, list_id, new_list)

              # get replicas from HashRingManager
              [_me | replicas] = Cloud.HashRingManager.get_preference_list(list_id, 3)
              Logger.info("#{state.id}: PUT '#{list_id}' (op: #{inspect(operation)}) → replicas: #{inspect(replicas)}")

              Enum.each(replicas, fn replica ->
                Task.start(fn ->
                  replicate(replica, list_id, new_list, state.id)
                end)
              end)

              {:reply, {:ok, :primary, new_list}, state}

            {:error, :not_found} ->
              {:reply, {:error, :not_found}, state}
          end
        else
          Logger.warning("#{state.id}: PUT for '#{list_id}', but primary is #{primary}")
          {:reply, {:error, :wrong_server, primary}, state}
        end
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
  def handle_cast({:replicate, list_id, shopping_list, from_server}, state) do
    ServerStorage.put(state.cache, state.db, list_id, shopping_list)

    Logger.info("#{state.id}: REPLICA '#{list_id}' (from #{from_server})")
    {:noreply, state}
  end


  @impl true
  def terminate(reason, state) do
    Logger.info("#{state.id}: Terminated (#{inspect(reason)})")
    CubDB.stop(state.db)
    :ets.delete(state.cache)
    :ok
  end


  # Helper to apply list operations
  defp apply_operation(list, operation, replica_id) do
    case operation do
      {:add_item, item_data} ->
        ListCRDT.add_item(list, item_data, replica_id)

      {:remove_item, item_id} ->
        ListCRDT.remove_item(list, item_id)

      {:update_item, item_id, item_data} ->
        ListCRDT.update_item(list, item_id, item_data, replica_id)

      #{:check_item, item_id} ->
      #  ListCRDT.check_item(list, item_id, replica_id)

      #{:uncheck_item, item_id} ->
      #  ListCRDT.uncheck_item(list, item_id, replica_id)

      # Direct merge (used on replication)
      #{:merge, other_list} ->
      #  ListCRDT.merge(list, other_list)
    end
  end
end
