defmodule Server do
  use GenServer
  require Logger

  @moduledoc """
  Server that stores shopping lists using a hash ring for distribution and replication.
  """

  defstruct [:id, :port, :data, :ring, :status, :timestamp]

  # {:ok, pid1} = Server.start_link(id: :server1, port: 5001)
  def start_link(opts) do
    id = Keyword.fetch!(opts, :id)
    GenServer.start_link(__MODULE__, opts, name: via(id))
  end

  defp via(id), do: {:via, Registry, {Server.Registry, id}}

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
    # ring = Keyword.fetch!(opts, :ring)

    data = :ets.new(:storage, [:set, :protected, read_concurrency: true])

    state = %__MODULE__{
      id: id,
      port: port,
      data: data,
      ring: nil, # ring removido
      status: :active,
      timestamp: 0
    }

    Logger.info("Server #{id} started at port #{port}")
    {:ok, state}
  end

  @impl true
  def handle_call({:put, list_id, shopping_list}, _from, state) do
    case state.status do
      :joining ->
        {:reply, {:error, :joining}, state}

      :leaving ->
        {:reply, {:error, :leaving}, state}

      :active ->
        # primary = HashRing.get_node(state.ring, list_id)
        # if primary == state.id do
          # Primary: writes locally and replicates
          new_counter = state.timestamp + 1
          :ets.insert(state.data, {list_id, shopping_list, new_counter})
          Logger.info("#{state.id}: PUT '#{list_id}' received and saved (timestamp=#{new_counter})")
            new_state = %{state | timestamp: new_counter}
          {:reply, {:ok, :primary}, new_state}
        # else
        #   # Not primary: inform the correct server
        #   Logger.warn("#{state.id}: Received PUT for '#{list_id}', but primary is #{primary}")
        #   {:reply, {:error, :wrong_server, primary}, state}
        # end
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
