defmodule Client.Manager do
  use GenServer
  require Logger

  alias ShopListCore.ListCRDT
  alias ShopListCore.Storage

  defstruct [
    :client_id,
    :cache,
    :db,
    :sync_queue    # %{list_id => [operations]} -> Queue to sync offline operations with servers
  ]

  # Client API -------------------------------------------------------------------------------
  def start_link(opts \\ []) do
    client_id = Keyword.get(opts, :client_id, "client_#{UUID.uuid4()}")
    GenServer.start_link(__MODULE__, [client_id: client_id], name: __MODULE__)
  end

  def create_list(opts \\ []) do
    GenServer.call(__MODULE__, {:create_list, opts}, 10_000)
  end

  def add_item(list_id, item_name, opts \\ []) do
    GenServer.call(__MODULE__, {:add_item, list_id, item_name, opts}, 10_000)
  end

  def remove_item(list_id, item_id) do
    GenServer.call(__MODULE__, {:remove_item, list_id, item_id}, 10_000)
  end

  def update_item(list_id, item_id, opts \\ []) do
    GenServer.call(__MODULE__, {:update_item, list_id, item_id, opts}, 10_000)
  end

  def get_list(list_id) do
    GenServer.call(__MODULE__, {:get_list, list_id}, 5_000)
  end

  def sync_list(list_id) do
    GenServer.call(__MODULE__, {:sync_list, list_id}, 15_000)
  end

  def inspect_list(list_id) do
    case get_list(list_id) do
      {:ok, crdt} ->
        IO.puts("\n=== Shopping List: #{crdt.name_lww.value} ===")
        IO.puts("ID: #{list_id}")
        IO.puts("Items:")

        if map_size(crdt.items) == 0 do
          IO.puts("  (empty)")
        else
          crdt.items
          |> Enum.each(fn {_item_id, item} ->
            acquired = ShopListCore.PNCounter.value(item.acquired_pn)
            quantity = ShopListCore.PNCounter.value(item.quantity_pn)
            status = if acquired > 0, do: "✓", else: "○"
            IO.puts("  #{status} #{item.name_lww.value} (qty: #{quantity})")
          end)
        end

        {:ok, crdt}   # Or just {:ok} if we don't want to see the raw shopping_list

      {:error, reason} ->
        IO.puts("\nError: #{inspect(reason)}")
        {:error, reason}
    end
  end


  # Callbacks -------------------------------------------------------------------------------
  @impl true
  def init(opts) do
    client_id = Keyword.fetch!(opts, :client_id)

    # Setup storage
    cache = :ets.new(:client_cache, [:set, :protected, read_concurrency: true])

    db_path = "data/client_#{client_id}"
    File.mkdir_p!(db_path)
    {:ok, db} = CubDB.start_link(data_dir: db_path)

    state = %__MODULE__{
      client_id: client_id,
      cache: cache,
      db: db,
      sync_queue: %{} #:queue.new()
    }

    # Load from disk
    Storage.load_all(state.cache, state.db)

    Logger.info("Client #{client_id} started (local-first mode)")
    {:ok, state}
  end


  @impl true
  def handle_call({:create_list, opts}, _from, state) do
    list_id = UUID.uuid4()
    name = Keyword.get(opts, :name, "Shopping List")

    new_list = ListCRDT.new(list_id, name, state.client_id)
    Storage.put(state.cache, state.db, list_id, new_list)

    Logger.info("[Client] Created list '#{list_id}' locally")

    # spawn(fn -> try_sync_create(list_id, new_list) end)

    {:reply, {:ok, list_id, new_list}, state}
  end


  @impl true
  def handle_call({:add_item, list_id, item_name, opts}, _from, state) do
    case Storage.get(state.cache, state.db, list_id) do
      {:ok, list} ->
        item_data = %{
          name: item_name,
          client_id: state.client_id,
          quantity: Keyword.get(opts, :quantity, 1),
          acquired: Keyword.get(opts, :acquired, 0)
        }
        operation = {:add_item, item_data}

        # Apply locally
        new_list = ListCRDT.add_item(list, item_data, state.client_id)
        Storage.put(state.cache, state.db, list_id, new_list)
        Logger.info("[Client] Added '#{item_name}' locally")

        new_state = enqueue_sync(state, list_id, operation)
        # spawn(fn -> try_sync_operations(list_id) end)

        {:reply, {:ok, item_name}, new_state}

      {:error, :not_found} ->
        {:reply, {:error, :list_not_found}, state}
    end
  end


  @impl true
  def handle_call({:remove_item, list_id, item_id}, _from, state) do
    case Storage.get(state.cache, state.db, list_id) do
      {:ok, list} ->
        operation = {:remove_item, item_id}

        new_list = ListCRDT.remove_item(list, item_id)
        Storage.put(state.cache, state.db, list_id, new_list)

        new_state = enqueue_sync(state, list_id, operation)
        #spawn(fn -> try_sync_operations(list_id) end)

        {:reply, {:ok, item_id}, new_state}

      {:error, :not_found} ->
        {:reply, {:error, :list_not_found}, state}
    end
  end


  @impl true
  def handle_call({:update_item, list_id, item_id, opts}, _from, state) do
    case Storage.get(state.cache, state.db, list_id) do
      {:ok, list} ->
        item_data =
          opts
          |> Keyword.take([:item_name, :incremented_quantity, :decremented_quantity,
                           :incremented_acquired, :decremented_acquired])
          |> Enum.into(%{})

        operation = {:update_item, item_id, item_data}

        new_list = ListCRDT.update_item(list, item_id, item_data, state.client_id)
        Storage.put(state.cache, state.db, list_id, new_list)

        new_state = enqueue_sync(state, list_id, operation)
        #spawn(fn -> try_sync_operations(list_id) end)

        {:reply, {:ok, item_id}, new_state}

      {:error, :not_found} ->
        {:reply, {:error, :list_not_found}, state}
    end
  end


  @impl true
  def handle_call({:get_list, list_id}, _from, state) do
    list = Storage.get(state.cache, state.db, list_id)
    {:reply, list, state}
  end


  @impl true
  def terminate(_reason, state) do
    CubDB.stop(state.db)
    :ets.delete(state.cache)
    :ok
  end


  # Auxiliar functions ---------------------------------------------------------------------
  defp enqueue_sync(state, list_id, operation) do
    sync_item = {operation, :os.system_time(:millisecond)}

    new_queue =
      state.sync_queue
      |> Map.get(list_id, [])
      |> Kernel.++([sync_item])

    %{state | sync_queue: Map.put(state.sync_queue, list_id, new_queue)}
  end
end
