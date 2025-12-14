defmodule Cloud.Dissemination do
  @moduledoc """
  Gossip dissemination protocol.
  Selects random peers and propagates membership state.
  """

  require Logger

  @doc "Selects random peers and sends membership state"
  def gossip_to_random_peers(node_id, membership, fanout \\ 2) do
    members = Cloud.Membership.members(membership)

    targets = members
    |> Enum.reject(fn member -> member == node_id end)
    |> Enum.take_random(min(fanout, length(members) - 1))

    Enum.each(targets, fn target ->
      send_gossip(target, node_id, membership)
    end)

    targets
  end

  defp send_gossip(target_node, from_node, membership) do
    try do
      GenServer.cast(
        {:via, Registry, {Cloud.Registry, {:gossip_manager, target_node}}},
        {:gossip, from_node, membership}
      )
    catch
      :exit, reason ->
        Logger.debug("Gossip to #{target_node} failed: #{inspect(reason)}")
    end
  end
end
