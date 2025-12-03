defmodule Cloud.Server do
  @moduledoc """
  Server that stores shopping lists using a hash ring for distribution and replication.
  Supports quorum-based replication through ReplicationManager.
  """

  use GenServer
  require Logger

  alias ShopListCore.ListCRDT

  defstruct [:id, :port, :data, :status]

  # Client API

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

  # Server Callbacks

  @impl true
  def init(opts) do
    id = Keyword.fetch!(opts, :id)
    port = Keyword.fetch!(opts, :port)
    data = :ets.new(:storage, [:set, :protected, read_concurrency: true])

    state = %__MODULE__{
      id: id,
      port: port,
      data: data,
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
        case :ets.lookup(state.data, list_id) do
          [{^list_id, _existing}] ->
            {:reply, {:error, :already_exists}, state}

          [] ->
            new_list = ListCRDT.new(list_id, metadata.name, state.id)
            :ets.insert(state.data, {list_id, new_list})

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
        case :ets.lookup(state.data, list_id) do
          [{^list_id, existing_crdt}] ->
            new_list = apply_operation(existing_crdt, operation, state.id)
            :ets.insert(state.data, {list_id, new_list})

            # ✅ MUDANÇA: Remove replicação manual
            Logger.info("#{state.id}: PUT '#{list_id}' (op: #{inspect(operation)})")
            {:reply, {:ok, state.id, new_list}, state}

          [] ->
            {:reply, {:error, :not_found}, state}
        end

      _ ->
        {:reply, {:error, state.status}, state}
    end
  end

  @impl true
  def handle_call({:get, list_id}, _from, state) do
    result = case :ets.lookup(state.data, list_id) do
      [{^list_id, shopping_list}] ->
        Logger.debug("#{state.id}: GET '#{list_id}' → found")
        {:ok, shopping_list}

      [] ->
        Logger.debug("#{state.id}: GET '#{list_id}' → not found")
        {:error, :not_found}
    end

    {:reply, result, state}
  end

  @impl true
  def handle_cast({:replicate, list_id, shopping_list, from_server}, state) do
    :ets.insert(state.data, {list_id, shopping_list})
    Logger.info("#{state.id}: REPLICA '#{list_id}' (from #{from_server})")
    {:noreply, state}
  end

  @impl true
  def terminate(reason, state) do
    Logger.info("#{state.id}: Terminated (#{inspect(reason)})")
    :ets.delete(state.data)
    :ok
  end

  defp apply_operation(list, operation, replica_id) do
    case operation do
      {:add_item, item_id, name, metadata} when is_binary(item_id) and is_binary(name) ->
        item_data = %{
          name: name,
          client_id: replica_id,
          quantity: Map.get(metadata, :quantity, 1),
          acquired: Map.get(metadata, :acquired, 0)
        }
        ListCRDT.add_item(list, item_data, replica_id)

      {:add_item, item_data} when is_map(item_data) ->
        # ✅ Verifica se item com mesmo nome já existe
        existing_item = Enum.find(list.items, fn {_id, item} ->
          item.name_lww.value == Map.get(item_data, :name)
        end)

        case existing_item do
          {item_id, existing} ->
            # Item já existe, incrementa quantidade
            quantity_to_add = Map.get(item_data, :quantity, 1)
            client_id = Map.get(item_data, :client_id, replica_id)

            # Cria novo PNCounter incrementado
            updated_quantity = ShopListCore.PNCounter.increment(
              existing.quantity_pn,
              client_id,
              quantity_to_add
            )

            updated_item = %{existing | quantity_pn: updated_quantity}
            new_items = Map.put(list.items, item_id, updated_item)

            %{list |
              items: new_items,
              timestamp: list.timestamp + 1,
              replica_id: replica_id
            }

          nil ->
            # Item não existe, cria novo
            ListCRDT.add_item(list, item_data, replica_id)
        end

      {:remove_item, item_id} ->
        ListCRDT.remove_item(list, item_id)

      {:update_item, item_id, item_data} ->
        ListCRDT.update_item(list, item_id, item_data, replica_id)

      {:mark_item, item_id} ->
        ListCRDT.update_item(list, item_id, %{}, replica_id)

      {:unmark_item, item_id} ->
        ListCRDT.update_item(list, item_id, %{}, replica_id)
    end
  end
end
