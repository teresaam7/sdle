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
    :list_sync,            # MapSet of ids of updated lists -> to sync offline list updates with servers
    :auto_pull_enabled     # true/false -> Enable/disable periodic fetching from server
  ]

  # Client API -------------------------------------------------------------------------------

  @doc "Starts the Client Manager GenServer"
  def start_link(opts \\ []) do
    client_id = Keyword.get(opts, :client_id, "client_#{UUID.uuid4()}")
    GenServer.start_link(__MODULE__, [client_id: client_id], name: __MODULE__)
  end

  @doc "Creates a new list locally and queues for sync"
  def create_list(opts \\ []) do
    GenServer.call(__MODULE__, {:create_list, opts}, 10_000)
  end

  @doc "Updates list name locally"
  def update_list_name(list_id, new_name) do
    GenServer.call(__MODULE__, {:update_list_name, list_id, new_name}, 10_000)
  end

  @doc "Adds item to list locally"
  def add_item(list_id, item_name, opts \\ []) do
    GenServer.call(__MODULE__, {:add_item, list_id, item_name, opts}, 10_000)
  end

  @doc "Removes item from list locally"
  def remove_item(list_id, item_id) do
    GenServer.call(__MODULE__, {:remove_item, list_id, item_id}, 10_000)
  end

  @doc "Updates item properties locally"
  def update_item(list_id, item_id, opts \\ []) do
    GenServer.call(__MODULE__, {:update_item, list_id, item_id, opts}, 10_000)
  end

  @doc "Retrieves a list from local storage"
  def get_list(list_id) do
    GenServer.call(__MODULE__, {:get_list, list_id}, 5_000)
  end

  @doc "Fetch list from servers and merge with local list."
  def sync_list_from_server(list_id) do
    GenServer.call(__MODULE__, {:sync_list_from_server, list_id}, 10_000)
  end

  @doc "Trigger sync of pending lists to servers."
  def sync_list_to_server(list_id) do
    GenServer.cast(__MODULE__, {:sync_list_to_server, list_id})
  end

  @doc "Bidirectional sync: push local list and pull from server"
  def sync_list(list_id) do
    GenServer.call(__MODULE__, {:sync_list, list_id}, 10_000)
  end

  @doc "Enables/disables automatic pulling from server"
  def toggle_auto_pull(enabled) do
    GenServer.call(__MODULE__, {:toggle_auto_pull, enabled}, 5_000)
  end

  @doc "Returns current auto-pull status"
  def get_auto_pull_status do
    GenServer.call(__MODULE__, :get_auto_pull_status, 5_000)
  end

  @doc "Returns all local list IDs with names"
  def show_local_lists do
    GenServer.call(__MODULE__, :show_local_lists, 10_000)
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
      list_sync: MapSet.new(),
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

    new_list = List.new(list_id, name, state.client_id)
    Storage.put(state.cache, state.db, list_id, new_list)
    Logger.info("[Client] Created list '#{list_id}' locally")

    new_state = enqueue_sync(state, list_id)
    GenServer.cast(self(), {:sync_list_to_server, list_id})
    {:reply, {:ok, list_id, new_list}, new_state}
  end


  @impl true
  def handle_call({:update_list_name, list_id, new_name}, _from, state) do
    case Storage.get(state.cache, state.db, list_id) do
      {:ok, list} ->
        updated_list = List.update_name(list, new_name, 0)
        Storage.put(state.cache, state.db, list_id, updated_list)
        Logger.info("[Client] Updated list name to '#{new_name}'")

        new_state = enqueue_sync(state, list_id)
        {:reply, {:ok, updated_list}, new_state}

      {:error, :not_found} ->
        {:reply, {:error, :list_not_found}, state}
    end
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

        new_list = List.add_item(list, item_data)
        Storage.put(state.cache, state.db, list_id, new_list)
        Logger.info("[Client] Added '#{item_name}' locally")

        new_state = enqueue_sync(state, list_id)
        {:reply, {:ok, item_name}, new_state}

      {:error, :not_found} ->
        {:reply, {:error, :list_not_found}, state}
    end
  end


  @impl true
  def handle_call({:remove_item, list_id, item_id}, _from, state) do
    case Storage.get(state.cache, state.db, list_id) do
      {:ok, list} ->
        new_list = List.remove_item(list, item_id)
        Storage.put(state.cache, state.db, list_id, new_list)

        new_state = enqueue_sync(state, list_id)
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

        new_list = List.update_item(list, item_id, item_data)
        Storage.put(state.cache, state.db, list_id, new_list)

        new_state = enqueue_sync(state, list_id)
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
  def handle_call(:show_local_lists, _from, state) do
    lists = Storage.list_ids_with_names(state.db)
    {:reply, lists, state}
  end


  @impl true
  def handle_call({:sync_list_from_server, list_id}, _from, state) do
    case Storage.get(state.cache, state.db, list_id) do
      {:ok, local_list} ->
        proxy = :rpc.call(@cloud_node, Cloud.Proxy.Supervisor, :random_proxy, [])

        case :rpc.call(@cloud_node, Cloud.Proxy, :get, [proxy, list_id]) do
          {:ok, server_list} ->
            # CRDT merge
            new_list = List.merge(local_list, server_list)
            Storage.put(state.cache, state.db, list_id, new_list)

            # Push merged back to server
            :rpc.call(@cloud_node, Cloud.Proxy.Supervisor, :put, [proxy, list_id, new_list])

            Logger.info("[Client] Synced list #{list_id}")
            {:reply, {:ok, new_list}, state}

          {:error, :not_found} ->
            # Create shopping list on server
            :rpc.call(@cloud_node, Cloud.Proxy.Supervisor, :create_list, [proxy, list_id, local_list])

            {:reply, {:ok, local_list}, state}

          error ->
            Logger.warning("[Client] Sync failed: #{inspect(error)}")
            {:reply, {:error, :sync_failed}, state}
        end

      {:error, :not_found} ->
        # If it doesn't exist locally fetch from server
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
  def handle_call({:sync_list, list_id}, _from, state) do
    new_state = if MapSet.member?(state.list_sync, list_id) do
      Logger.debug("[Client] Force sync: pushing pending changes for #{list_id}")
      try_sync_list(state, list_id)
    else
      state
    end

    case Storage.get(new_state.cache, new_state.db, list_id) do
      {:ok, local_list} ->
        proxy = :rpc.call(@cloud_node, Cloud.Proxy.Supervisor, :random_proxy, [])

        case :rpc.call(@cloud_node, Cloud.Proxy, :get, [proxy, list_id]) do
          {:ok, server_list} ->
            merged_list = List.merge(local_list, server_list)
            Storage.put(new_state.cache, new_state.db, list_id, merged_list)
            :rpc.call(@cloud_node, Cloud.Proxy, :put, [proxy, list_id, merged_list])
            Logger.info("[Client] Force synced list #{list_id} (bidirectional)")
            {:reply, {:ok, merged_list}, new_state}

          {:error, :not_found} ->
            :rpc.call(@cloud_node, Cloud.Proxy, :create_list, [proxy, list_id, local_list])
            {:reply, {:ok, local_list}, new_state}

          error ->
            Logger.warning("[Client] Force sync failed: #{inspect(error)}")
            {:reply, {:error, :sync_failed}, new_state}
        end

      {:error, :not_found} ->
        {:reply, {:error, :list_not_found}, new_state}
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
  def handle_cast({:sync_list_to_server, list_id}, state) do
    if MapSet.member?(state.list_sync, list_id) do
      Logger.debug("[Client] Syncing list #{list_id} to server")
      new_state = try_sync_list(state, list_id)
      {:noreply, new_state}
    else
      {:noreply, state}
    end
  end


  @impl true
  def handle_info(:periodic_sync, state) do
    if state.auto_pull_enabled and MapSet.size(state.list_sync) > 0 do
      Logger.debug("[Client] Auto-sync: #{MapSet.size(state.list_sync)} lists pending")

      Enum.each(state.list_sync, fn list_id ->
        GenServer.cast(self(), {:sync_list_to_server, list_id})
      end)
    end

    schedule_periodic_sync()
    {:noreply, state}
  end

  @impl true
  def handle_info(:periodic_pull, state) do
    if state.auto_pull_enabled do
      # Fetch all local lists from server
      all_list_ids = Storage.list_keys(state.db)

      if length(all_list_ids) > 0 do
        Logger.debug("[Client] Auto-pull: Fetching #{length(all_list_ids)} lists from server")

        Enum.each(all_list_ids, fn list_id ->
          spawn(fn ->
            case sync_list_from_server(list_id) do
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
  defp enqueue_sync(state, list_id) do
    %{state | list_sync: MapSet.put(state.list_sync, list_id)}
  end


  defp try_sync_list(state, list_id) do
    case Storage.get(state.cache, state.db, list_id) do
      {:ok, local_list} ->
        case send_list_with_retry(list_id, local_list) do
          :ok ->
            Logger.info("[Client] Successfully synced list #{list_id} to server")
            %{state | list_sync: MapSet.delete(state.list_sync, list_id)}

          {:error, reason} ->
            Logger.warning("[Client] Failed to sync list #{list_id}: #{inspect(reason)}")
            state
        end

      {:error, :not_found} ->
        Logger.warning("[Client] List #{list_id} not found locally, removing from sync queue")
        %{state | list_sync: MapSet.delete(state.list_sync, list_id)}
    end
  end


  defp send_list_with_retry(list_id, local_list, attempts \\ 3, excluded_proxies \\ []) do
    proxy_result = :rpc.call(@cloud_node, Cloud.Proxy.Supervisor, :random_proxy, [excluded_proxies])

    case proxy_result do
      {:badrpc, reason} ->
        Logger.warning("[Client] Cloud node unavailable: #{inspect(reason)}")
        {:error, :server_unavailable}

      nil ->
        Logger.warning("[Client] No proxies available (excluded: #{inspect(excluded_proxies)})")
        {:error, :no_proxies_available}

      proxy ->
        case send_list_to_server(proxy, list_id, local_list) do
          :ok -> :ok

          {:error, :proxy_unavailable} when attempts > 1 ->
            Logger.debug("[Client] Proxy #{proxy} failed, retrying with different proxy (#{attempts - 1} attempts left)")
            Process.sleep(100)
            send_list_with_retry(list_id, local_list, attempts - 1, [proxy | excluded_proxies])

          {:error, reason} -> {:error, reason}
        end
    end
  end


  defp send_list_to_server(proxy, list_id, local_list) do
    try do
      case :rpc.call(@cloud_node, Cloud.Proxy, :get, [proxy, list_id]) do
        {:badrpc, reason} ->
          Logger.warning("[Client] Proxy unavailable: #{inspect(reason)}")
          {:error, :proxy_unavailable}

        {:ok, server_list} ->
          new_list = List.merge(local_list, server_list)
          case :rpc.call(@cloud_node, Cloud.Proxy, :put, [proxy, list_id, new_list]) do
            {:ok, _} ->
              Logger.debug("[Client] List #{list_id} updated on server")
              :ok
            {:badrpc, reason} ->
              Logger.warning("[Client] Proxy unavailable: #{inspect(reason)}")
              {:error, :proxy_unavailable}
            {:error, reason} -> {:error, reason}
          end

        {:error, :not_found} ->
          create_list_on_server(proxy, list_id, local_list)

        {:error, {:quorum_not_reached, _, _}} ->
          Logger.debug("CHEGOU AQUII 2 - Quorum failed, creating list")
          create_list_on_server(proxy, list_id, local_list)

        {:error, reason} ->
          Logger.warning("[Client] Error from proxy #{proxy}: #{inspect(reason)}")
          {:error, reason}
      end
    catch
      :exit, reason ->
        Logger.error("[Client] Server unreachable: #{inspect(reason)}")
        {:error, :server_unavailable}
    end
  end


  # Private functions
  defp schedule_periodic_sync do
    Process.send_after(self(), :periodic_sync, 15_000)
  end

  defp schedule_periodic_pull do
    Process.send_after(self(), :periodic_pull, 30_000)
  end

  defp create_list_on_server(proxy, list_id, local_list) do
    case :rpc.call(@cloud_node, Cloud.Proxy, :create_list, [proxy, list_id, local_list]) do
      {:ok, _list, _successful_nodes} ->
        Logger.debug("[Client] List #{list_id} created on server")
        :ok

      {:error, :already_exists} ->
        send_list_to_server(proxy, list_id, local_list)

      {:badrpc, reason} ->
        Logger.warning("[Client] Proxy #{proxy} unavailable: #{inspect(reason)}")
        {:error, :proxy_unavailable}

      {:error, reason} ->
        {:error, reason}
    end
  end
end
