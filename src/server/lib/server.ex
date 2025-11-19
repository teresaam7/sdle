defmodule Server do
  use GenServer
  require Logger

  @moduledoc """
  Server that stores shopping lists using a hash ring for distribution and replication.
  """

  defstruct [:id, :port, :data, :ring, :status]


  # inicia um novo processo GenServer para um servidor de listas de compras.
  def start_link(opts) do
    id = Keyword.fetch!(opts, :id)
    GenServer.start_link(__MODULE__, opts, name: via(id))
  end

  defp via(id), do: {:via, Registry, {Server.Registry, id}}


  # guarda lista de compras identificada pelo list_id-> retorna {:ok, :primary} se for o servidor primário.
  def put(server_id, list_id, shopping_list) do
    GenServer.call(via(server_id), {:put, list_id, shopping_list}, 10_000)
  end


  # obtem lista de compras com o list_id-> retorna {:ok, shopping_list, timestamp} ou {:error, :not_found}.
  def get(server_id, list_id) do
    GenServer.call(via(server_id), {:get, list_id}, 5_000)
  end


  # replicação entre servidores
  def replicate(server_id, list_id, shopping_list, from_server) do
    GenServer.cast(via(server_id), {:replicate, list_id, shopping_list, from_server})
  end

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
      status: :active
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
          timestamp = :os.system_time(:millisecond)
          :ets.insert(state.data, {list_id, shopping_list, timestamp})

          # Get N-1 replicas (successor servers)
          # [_me | replicas] = HashRing.get_preference_list(state.ring, list_id, 3)

          # Logger.info("#{state.id}: PUT '#{list_id}' (primary) → replicating to #{inspect(replicas)}")

          # Asynchronous replication to replicas
          # Enum.each(replicas, fn replica ->
          #   Task.start(fn ->
          #     replicate(replica, list_id, shopping_list, state.id)
          #   end)
          # end)

          {:reply, {:ok, :primary}, state}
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
    timestamp = :os.system_time(:millisecond)
    :ets.insert(state.data, {list_id, shopping_list, timestamp})

    Logger.info("#{state.id}: REPLICA '#{list_id}' (de #{from_server})")
    {:noreply, state}
  end

  @impl true
  def terminate(reason, state) do
    Logger.info("#{state.id}: Terminated (#{inspect(reason)})")
    :ets.delete(state.data)
    :ok
  end
end
