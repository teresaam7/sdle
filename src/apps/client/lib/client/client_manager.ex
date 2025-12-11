defmodule Client.Manager do
  use GenServer
  require Logger

  alias ShopListCore.List
  alias ShopListCore.Storage

  @cloud_node :"cloud@127.0.0.1"

  defstruct [
    :client_id,
    :cache,
    :db,
    :sync_queue,           # %{list_id => [operations]} -> Queue to sync offline operations with servers
    :auto_pull_enabled     # true/false -> Enable/disable periodic fetching from server
  ]

  def push_list(list) do
    list_id = list.id
    proxy = :rpc.call(@cloud_node, Cloud.Proxy.Supervisor, :random_proxy, [])
    :rpc.call(@cloud_node, Cloud.Proxy, :put, [proxy, list_id, {:full_list, list}])
  end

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

  def update_list_name(list_id, new_name) do
    GenServer.call(__MODULE__, {:update_list_name, list_id, new_name}, 10_000)
  end

  def get_list(list_id) do
    GenServer.call(__MODULE__, {:get_list, list_id}, 5_000)
  end

  @doc "Fetch list from servers and merge with local list."
  def sync_list(list_id) do
    GenServer.call(__MODULE__, {:sync_list, list_id}, 10_000)
  end


  @doc "Trigger sync of pending operations for a list to servers."
  def sync_operations(list_id) do
    GenServer.cast(__MODULE__, {:sync_operations, list_id})
  end

  def toggle_auto_pull(enabled) do
    GenServer.call(__MODULE__, {:toggle_auto_pull, enabled}, 5_000)
  end

  def get_auto_pull_status do
    GenServer.call(__MODULE__, :get_auto_pull_status, 5_000)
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
            qty = ShopListCore.PNCounter.value(item.quantity_pn)
            acq = ShopListCore.PNCounter.value(item.acquired_pn)
            status = if qty == acq, do: "✓", else: "○"
            IO.puts("  #{status} #{item.name_lww.value} (qty: #{quantity}, acquired: #{acquired})")
          end)
        end

        {:ok, crdt}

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
      sync_queue: %{},
      auto_pull_enabled: true
    }

    # Load from disk
    Storage.load_all(state.cache, state.db)

    schedule_periodic_sync()
    schedule_periodic_pull()

    Logger.info("Client #{client_id} started (local-first mode, auto-pull enabled)")
    {:ok, state}
  end


  @impl true
  def handle_call({:create_list, opts}, _from, state) do
    list_id = UUID.uuid4()
    name = Keyword.get(opts, :name, "Shopping List")
    operation = {:create_list, %{name: name}}

  new_list = List.new(list_id, name)
    Storage.put(state.cache, state.db, list_id, new_list)

    Logger.info("[Client] Created list '#{list_id}' locally")

    new_state = enqueue_sync(state, list_id, operation)
    GenServer.cast(self(), {:sync_operations, list_id})

    {:reply, {:ok, list_id, new_list}, new_state}
  end


  @impl true
  def handle_call({:add_item, list_id, item_name, opts}, _from, state) do
    case Storage.get(state.cache, state.db, list_id) do
      {:ok, list} ->
        item_id = UUID.uuid4()
        item_data = %{
          id: item_id,
          name: item_name,
          client_id: state.client_id,
          quantity: Keyword.get(opts, :quantity, 1),
          acquired: Keyword.get(opts, :acquired, 0)
        }
        operation = {:add_item, item_data}

        new_list = List.add_item(list, item_data)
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

        new_list = List.remove_item(list, item_id)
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
                          :incremented_acquired, :decremented_acquired,
                          :enable_checked, :disable_checked])
          |> Enum.into(%{})
          |> Map.put(:client_id, state.client_id)

        operation = {:update_item, item_id, item_data}

        new_list = List.update_item(list, item_id, item_data)
        Storage.put(state.cache, state.db, list_id, new_list)

        new_state = enqueue_sync(state, list_id, operation)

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
  def handle_call({:sync_list, list_id}, _from, state) do
    case Storage.get(state.cache, state.db, list_id) do
      {:ok, local_list} ->
        proxy = :rpc.call(@cloud_node, Cloud.Proxy.Supervisor, :random_proxy, [])

        case :rpc.call(@cloud_node, Cloud.Proxy, :get, [proxy, list_id]) do
          {:ok, server_list} ->
            # CRDT merge
            merged = List.merge(local_list, server_list)
            Storage.put(state.cache, state.db, list_id, merged)

            # Push merged back to server
            :rpc.call(@cloud_node, Cloud.Proxy.Supervisor, :put, [proxy, list_id, {:merge, merged}])

            Logger.info("[Client] Synced list #{list_id}")
            {:reply, {:ok, merged}, state}

          {:error, :not_found} ->
            # Create shopping list on server
            metadata = %{name: local_list.name_lww.value}
            :rpc.call(@cloud_node, Cloud.Proxy.Supervisor, :create_list, [proxy, list_id, metadata])

            {:reply, {:ok, local_list}, state}

          error ->
            Logger.warning("[Client] Sync failed: #{inspect(error)}")
            {:reply, {:error, :sync_failed}, state}
        end

      {:error, :not_found} ->
        # Não tem localmente? Tentar buscar do servidor
        Logger.info("[Client] List not found locally, fetching from server")

        proxy = :rpc.call(@cloud_node, Cloud.Proxy.Supervisor, :random_proxy, [])

        case :rpc.call(@cloud_node, Cloud.Proxy, :get, [proxy, list_id]) do
          {:ok, server_list} ->
            Storage.put(state.cache, state.db, list_id, server_list)
            Logger.info("[Client] Fetched and saved list #{list_id}")
            {:reply, {:ok, server_list}, state}

          error ->
            Logger.warning("[Client] Failed to fetch: #{inspect(error)}")
            {:reply, {:error, :list_not_found}, state}
        end
    end
  end


  @impl true
  def handle_call({:update_list_name, list_id, new_name}, _from, state) do
    case Storage.get(state.cache, state.db, list_id) do
      {:ok, list} ->
        updated_list = List.update_name(list, new_name, 0)
        Storage.put(state.cache, state.db, list_id, updated_list)
        operation = {:update_list_name, %{new_name: new_name}}

        Logger.info("[Client] Updated list name to '#{new_name}'")

        new_state = enqueue_sync(state, list_id, operation)
        {:reply, {:ok, updated_list}, new_state}

      {:error, :not_found} ->
        {:reply, {:error, :list_not_found}, state}
    end
  end

  @impl true
  def handle_call({:toggle_auto_pull, enabled}, _from, state) do
    status = if enabled, do: "enabled", else: "disabled"
    Logger.info("[Client] Auto-pull #{status}")
    {:reply, :ok, %{state | auto_pull_enabled: enabled}}
  end

  @impl true
  def handle_call(:get_auto_pull_status, _from, state) do
    {:reply, state.auto_pull_enabled, state}
  end


  @impl true
  def handle_cast({:sync_operations, list_id}, state) do
    case Map.get(state.sync_queue, list_id) do
      nil ->
        {:noreply, state}

      [] ->
        {:noreply, state}

      operations ->
        Logger.debug("[Client] Syncing #{length(operations)} operations for #{list_id}")
        new_state = try_sync_operations(state, list_id, operations)

        {:noreply, new_state}
    end
  end


  @impl true
  def handle_info(:periodic_sync, state) do
   # Logger.debug("BIP")   # este log estava-me a incomodar profundamente :(
    if map_size(state.sync_queue) > 0 do
      Logger.debug("[Client] Auto-sync: #{map_size(state.sync_queue)} lists pending")

      Enum.each(state.sync_queue, fn {list_id, operations} ->
        if length(operations) > 0 do
          GenServer.cast(self(), {:sync_operations, list_id})
        end
      end)
    end

    schedule_periodic_sync()
    {:noreply, state}
  end

  @impl true
  def handle_info(:periodic_pull, state) do
    if state.auto_pull_enabled do
      # Buscar todas as listas locais do servidor
      all_list_ids = Storage.list_keys(state.db)

      if length(all_list_ids) > 0 do
        Logger.debug("[Client] Auto-pull: Fetching #{length(all_list_ids)} lists from server")

        Enum.each(all_list_ids, fn list_id ->
          spawn(fn ->
            case sync_list(list_id) do
              {:ok, _} -> Logger.debug("[Client] Auto-pulled list #{list_id}")
              {:error, reason} -> Logger.debug("[Client] Auto-pull failed for #{list_id}: #{inspect(reason)}")
            end
          end)
        end)
      end
    end

    schedule_periodic_pull()
    {:noreply, state}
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


  defp try_sync_operations(state, list_id, operations) do
    {successful, failed} =
      Enum.reduce(operations, {[], []}, fn {operation, timestamp}, {acc_success, acc_fail} ->
        case send_operation_with_retry(list_id, operation) do
          :ok ->
            Logger.debug("[Client] Synced operation: #{inspect(operation)}")
            {acc_success ++ [{operation, timestamp}], acc_fail}

          {:error, reason} ->
            Logger.warning("[Client] Failed to sync operation: #{inspect(reason)}")
            {acc_success, acc_fail ++ [{operation, timestamp}]}
        end
      end)

    Logger.info("[Client] Sync result: #{length(successful)} succeeded, #{length(failed)} failed")

    # Update queue with the operations that failed
    new_queue = if length(failed) > 0 do
      Map.put(state.sync_queue, list_id, failed)
    else
      Map.delete(state.sync_queue, list_id)
    end

    %{state | sync_queue: new_queue}
  end


  defp send_operation_with_retry(list_id, operation, attempts \\ 3, excluded_proxies \\ []) do
    proxy = :rpc.call(@cloud_node, Cloud.Proxy.Supervisor, :random_proxy, [excluded_proxies])

    if is_nil(proxy) do
      Logger.warning("[Client] No proxies available (excluded: #{inspect(excluded_proxies)})")
      {:error, :no_proxies_available}
    else
      case send_operation_to_server(proxy, list_id, operation) do
        :ok ->
          :ok

        {:error, :proxy_unavailable} when attempts > 1 ->
          Logger.debug("[Client] Proxy #{proxy} failed, retrying with different proxy (#{attempts - 1} attempts left)")
          Process.sleep(100)
          send_operation_with_retry(list_id, operation, attempts - 1, [proxy | excluded_proxies])

        {:error, reason} ->
          {:error, reason}
      end
    end
  end


  defp send_operation_to_server(proxy, list_id, operation) do
    try do
      case operation do
        {:create_list, metadata} ->
          case :rpc.call(@cloud_node, Cloud.Proxy, :create_list, [proxy, list_id, metadata]) do
            {:ok, _crdt, _successful_nodes} ->
              Logger.debug("[Client] List #{list_id} created on server")
              :ok

            {:error, :already_exists} ->
              Logger.debug("[Client] List #{list_id} already exists on server")
              :ok

            {:badrpc, reason} ->
              Logger.warning("[Client] Proxy #{proxy} unavailable: #{inspect(reason)}")
              {:error, :proxy_unavailable}

            {:error, reason} ->
              {:error, reason}
          end

        # Other operations (add, remove, update)
        _ ->
          case :rpc.call(@cloud_node, Cloud.Proxy, :put, [proxy, list_id, operation]) do
            {:ok, _successful_nodes} ->
              :ok

            {:error, :not_found} ->
              Logger.warning("[Client] List #{list_id} not found on server")
              {:error, :not_found}

            {:badrpc, reason} ->
              Logger.warning("[Client] Proxy #{proxy} unavailable: #{inspect(reason)}")
              {:error, :proxy_unavailable}

            {:error, reason} ->
              {:error, reason}
          end
      end
    catch
      :exit, reason ->
        Logger.error("[Client] Server unreachable: #{inspect(reason)}")
        {:error, :server_unavailable}
    end
  end

  defp schedule_periodic_sync do
    Process.send_after(self(), :periodic_sync, 15_000)
  end

  defp schedule_periodic_pull do
    Process.send_after(self(), :periodic_pull, 30_000)
  end

end
