defmodule Cloud.Replication.HintedHandoff do
  @moduledoc """
  Armazena hints para nós temporariamente indisponíveis.
  """

  use GenServer
  require Logger

  @retry_interval 10_000
  @max_hints 1000

  defstruct hints: %{}

  # Hinted Handoff API -----------------------------------------------------------

  @doc "Starts the HintedHandoff GenServer"
  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc "Stores a hint for a temporarily unavailable node"
  def store_hint(node, list_id, list) do
    GenServer.cast(__MODULE__, {:store_hint, node, list_id, list})
  end

  @doc "Delivers all stored hints when a node recovers"
  def node_recovered(node) do
    GenServer.cast(__MODULE__, {:node_recovered, node})
  end

  @doc "Returns hint statistics"
  def stats do
    GenServer.call(__MODULE__, :stats)
  end


  # Callbacks -------------------------------------------------------------------------------

  @impl true
  def init(_opts) do
    schedule_retry()
    Logger.info("HintedHandoff started (max_hints: #{@max_hints})")
    {:ok, %__MODULE__{}}
  end

  @impl true
  def handle_cast({:store_hint, node, list_id, list}, state) do
    if map_size(state.hints) < @max_hints do
      hint = %{list_id: list_id, list: list, timestamp: now()}
      hints = Map.update(state.hints, node, [hint], &[hint | &1])
      Logger.debug("Stored hint for node #{node}, list #{list_id}")
      {:noreply, %{state | hints: hints}}
    else
      Logger.warning("Max hints reached, dropping hint for #{node}")
      {:noreply, state}
    end
  end

  @impl true
  def handle_cast({:node_recovered, node}, state) do
    case Map.get(state.hints, node) do
      nil ->
        {:noreply, state}

      hints ->
        Logger.info("Delivering #{length(hints)} hints to #{node}")

        Enum.each(hints, fn hint ->
          try do
            Cloud.Server.put(node, hint.list_id, hint.list)
          catch
            _, _ -> :ok
          end
        end)

        {:noreply, %{state | hints: Map.delete(state.hints, node)}}
    end
  end

  @impl true
  def handle_call(:stats, _from, state) do
    stats = %{
      total_hints: state.hints |> Map.values() |> Enum.map(&length/1) |> Enum.sum(),
      by_node: Map.new(state.hints, fn {node, hints} -> {node, length(hints)} end)
    }
    {:reply, stats, state}
  end

  @impl true
  def handle_info(:retry_hints, state) do
    new_hints =
      Enum.reduce(state.hints, %{}, fn {node, hints}, acc ->
        remaining =
          Enum.reject(hints, fn hint ->
            try do
              case Cloud.Server.put(node, hint.list_id, hint.list) do
                {:ok, _, _} -> true
                _ -> false
              end
            catch
              _, _ -> false
            end
          end)

        if remaining == [], do: acc, else: Map.put(acc, node, remaining)
      end)

    schedule_retry()
    {:noreply, %{state | hints: new_hints}}
  end


  defp schedule_retry do
    Process.send_after(self(), :retry_hints, @retry_interval)
  end

  defp now, do: System.system_time(:millisecond)
end
