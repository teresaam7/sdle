defmodule Cloud.Heartbeat do
  @moduledoc """
  Sends periodic heartbeat messages to inform other nodes this node is alive.
  """

  require Logger

  @doc "Sends heartbeat messages to all target nodes"
  def send_heartbeat(node_id, target_nodes) when is_list(target_nodes) do
    Enum.each(target_nodes, fn target ->
      if target != node_id do
        send_to_node(target, node_id)
      end
    end)
  end

  defp send_to_node(target_node, from_node) do
    try do
      GenServer.cast(
        {:via, Registry, {Cloud.Registry, {:gossip_manager, target_node}}},
        {:heartbeat, from_node}
      )
    catch
      :exit, _reason ->
        Logger.debug("Heartbeat to #{target_node} failed")
    end
  end
end
