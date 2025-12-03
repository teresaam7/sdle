defmodule Client.Manager do
  use GenServer
  require Logger

  alias Common.Storage
  alias ShopListCore.ListCRDT

  defstruct [
    :client_id,
    :cache,
    :db,
    :sync_queue   # Queue to sync offline operations with servers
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


"""
  def create_list(opts \\ []) do
    list_id = UUID.uuid4()
    metadata = %{
      name: Keyword.get(opts, :name, "Shopping List")
    }

    primary = Cloud.HashRingManager.get_primary(list_id)

    case Cloud.Server.create_list(primary, list_id, metadata) do
      {:ok, crdt} ->
        Logger.info("List '#{list_id}' created.")
        {:ok, list_id, crdt}  # Agora retorna list_id também

      {:error, :already_exists} ->
        Logger.warning("List '#{list_id}' already exists.")
        {:error, :already_exists}

      error ->
        Logger.error("Failed to create list: #{inspect(error)}.")
        error
    end
  end


  def add_item(list_id, item_name, client_id, opts \\ []) do
    item_data = %{
      name: item_name,
      client_id: client_id,
      quantity: Keyword.get(opts, :quantity, 1),
      acquired: Keyword.get(opts, :acquired, 0)
    }
    operation = {:add_item, item_data}

    primary = Cloud.HashRingManager.get_primary(list_id)

    case Cloud.Server.put(primary, list_id, operation) do
      {:ok, :primary, _crdt} ->
        Logger.info("Item added.")
        {:ok, item_name}

      {:error, :not_found} ->
        Logger.error("List '#{list_id}' not found.")
        {:error, :list_not_found}

      error ->
        error
    end
  end


  def remove_item(list_id, item_id) do
    primary = Cloud.HashRingManager.get_primary(list_id)
    operation = {:remove_item, item_id}

    Cloud.Server.put(primary, list_id, operation)
  end


  def update_item(list_id, item_id, opts \\ []) do
    item_data =
      opts
      |> Keyword.take([:item_name, :client_id, :incremented_quantity, :decremented_quantity, :incremented_acquired, :decremented_acquired])
      |> Enum.into(%{})

    operation = {:update_item, item_id, item_data}

    primary = Cloud.HashRingManager.get_primary(list_id)

    Cloud.Server.put(primary, list_id, operation)
  end


  # Auxiliar functions to see the shopping list
  def get_list(list_id) do
    primary = Cloud.HashRingManager.get_primary(list_id)

    case Cloud.Server.get(primary, list_id) do
      {:ok, shopping_list} ->
        #Logger.info("List '#{list_id}' retrieved.")
        {:ok, shopping_list}

      {:error, :not_found} ->
        #Logger.error("List '#{list_id}' not found.")
        {:error, :not_found}
    end
  end
"""
end
