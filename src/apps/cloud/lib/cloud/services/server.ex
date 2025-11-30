defmodule Cloud.Server do
  @moduledoc """
  Server that stores shopping lists using a hash ring for distribution and replication.
  """

  use GenServer
  require Logger

  alias ShopListCore.ListCRDT

  defstruct [:id, :port, :data, :status, :timestamp]

  # {:ok, pid1} = Cloud.Server.start_link(id: :server1, port: 5001)
  def start_link(opts) do
    id = Keyword.fetch!(opts, :id)
    GenServer.start_link(__MODULE__, opts, name: via(id))
  end

  defp via(id), do: {:via, Registry, {Server.Registry, id}}

  def create_list(server_id, list_id, metadata) do
    GenServer.call(via(server_id), {:create_list, list_id, metadata}, 10_000)
  end

  def put(server_id, list_id, shopping_list) do
    GenServer.call(via(server_id), {:put, list_id, shopping_list}, 10_000)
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

    data = :ets.new(:storage, [:set, :protected, read_concurrency: true])

    state = %__MODULE__{
      id: id,
      port: port,
      data: data,
      status: :active,
      timestamp: 0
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
          case :ets.lookup(state.data, list_id) do
            [{^list_id, _existing}] ->
              {:reply, {:error, :already_exists}, state}

            [] ->
              new_list = ListCRDT.new(list_id, metadata.name)
              :ets.insert(state.data, {list_id, new_list})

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
  def handle_call({:put, list_id, shopping_list}, _from, state) do
    case state.status do
      :joining ->
        {:reply, {:error, :joining}, state}

      :leaving ->
        {:reply, {:error, :leaving}, state}

      :active ->
          primary = Cloud.HashRingManager.get_primary(list_id)

          if primary == state.id do
          # primary: write and replicate
          new_counter = state.timestamp + 1
          :ets.insert(state.data, {list_id, shopping_list, new_counter})

          # get replicas from HashRingManager
          [_me | replicas] = Cloud.HashRingManager.get_preference_list(list_id, 3)

          Logger.info("#{state.id}: PUT '#{list_id}' (ts=#{new_counter}) → replicas: #{inspect(replicas)}")
          Enum.each(replicas, fn replica ->
            Task.start(fn ->
              replicate(replica, list_id, shopping_list, state.id)
            end)
          end)

          new_state = %{state | timestamp: new_counter}
          {:reply, {:ok, :primary}, new_state}
        else

          Logger.warning("#{state.id}: PUT for '#{list_id}', but primary is #{primary}")
          {:reply, {:error, :wrong_server, primary}, state}
        end
    end
  end

  @impl true
  def handle_call({:get, list_id}, _from, state) do
    result = case :ets.lookup(state.data, list_id) do
      [{^list_id, shopping_list, timestamp}] ->
        Logger.debug("#{state.id}: GET '#{list_id}' → found")
        {:ok, shopping_list, timestamp}

      [] ->
        Logger.debug("#{state.id}: GET '#{list_id}' → not found")
        {:error, :not_found}
    end

    {:reply, result, state}
  end

  @impl true
  def handle_cast({:replicate, list_id, shopping_list, from_server}, state) do
    timestamp = state.timestamp + 1
    :ets.insert(state.data, {list_id, shopping_list, timestamp})

    Logger.info("#{state.id}: REPLICA '#{list_id}' (from #{from_server}) (timestamp=#{timestamp})")

    new_state = %{state | timestamp: timestamp}
    {:noreply, new_state}
  end

  @impl true
  def terminate(reason, state) do
    Logger.info("#{state.id}: Terminated (#{inspect(reason)})")
    :ets.delete(state.data)
    :ok
  end
end
