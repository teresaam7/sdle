defmodule Cloud.FailureDetection do
  @moduledoc """
  Simple timeout-based failure detection.
  Tracks last heartbeat timestamp per node and detects failures.
  """

  @doc "Creates a new empty heartbeat tracker"
  def new do
    %{}
  end

  @doc "Records current timestamp for a node"
  def record_heartbeat(heartbeats, node_id) do
    Map.put(heartbeats, node_id, current_timestamp())
  end

  @doc "Returns nodes that haven't sent heartbeat within timeout"
  def detect_failures(heartbeats, timeout_ms) do
    now = current_timestamp()
    cutoff = now - timeout_ms

    heartbeats
    |> Enum.filter(fn {_node_id, last_seen} -> last_seen < cutoff end)
    |> Enum.map(fn {node_id, _} -> node_id end)
  end

  @doc "Returns nodes that sent heartbeat within timeout"
  def alive_nodes(heartbeats, timeout_ms) do
    now = current_timestamp()
    cutoff = now - timeout_ms

    heartbeats
    |> Enum.filter(fn {_node_id, last_seen} -> last_seen >= cutoff end)
    |> Enum.map(fn {node_id, _} -> node_id end)
  end

  @doc "Removes a node from heartbeat tracking"
  def remove_node(heartbeats, node_id) do
    Map.delete(heartbeats, node_id)
  end

  defp current_timestamp do
    System.monotonic_time(:millisecond)
  end
end
