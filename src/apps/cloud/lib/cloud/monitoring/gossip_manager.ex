defmodule Cloud.GossipManager do
  @moduledoc """
  manages gossip protocol: membership , failure detection,heartbeat , and dissemination.
  """

  use GenServer
  require Logger

  alias Cloud.{Membership, FailureDetection, Heartbeat, Dissemination}

  defstruct [
    :node_id,
    :membership,
    :counter,
    :last_heartbeat,
    :seed_nodes,
    :gossip_interval,
    :failure_timeout
  ]

  # Gossip API -----------------------------------------------------------

  @doc "Starts the GossipManager GenServer"
  def start_link(opts) do
    node_id = Keyword.fetch!(opts, :node_id)
    GenServer.start_link(__MODULE__, opts, name: via(node_id))
  end

  @doc "Returns current membership list"
  def get_members(node_id) do
    GenServer.call(via(node_id), :get_members)
  end

  @doc "Returns the full membership CRDT state"
  def get_membership_state(node_id) do
    GenServer.call(via(node_id), :get_membership_state)
  end


# Callbacks -------------------------------------------------------------------------------

  @impl true
  def init(opts) do
    node_id = Keyword.fetch!(opts, :node_id)

    config = Application.get_env(:cloud, :gossip, [])
    seed_nodes = Keyword.get(config, :seed_nodes, [])
    gossip_interval = Keyword.get(config, :gossip_interval, 2_000)
    failure_timeout = Keyword.get(config, :failure_timeout, 10_000)

    membership = Membership.new()
    membership = Membership.add_member(membership, node_id, node_id, 0)

    state = %__MODULE__{
      node_id: node_id,
      membership: membership,
      counter: 1,
      last_heartbeat: FailureDetection.new(),
      seed_nodes: seed_nodes,
      gossip_interval: gossip_interval,
      failure_timeout: failure_timeout
    }

    state = record_own_heartbeat(state)

    schedule_gossip(state.gossip_interval)
    schedule_failure_check(state.failure_timeout)

    Logger.info("GossipManager #{node_id} started with seeds: #{inspect(seed_nodes)}")

    if node_id not in seed_nodes do
      contact_seeds(state)
    end

    {:ok, state}
  end

  @impl true
  def handle_call(:get_members, _from, state) do
    members = Membership.members(state.membership)
    {:reply, members, state}
  end

  @impl true
  def handle_call(:get_membership_state, _from, state) do
    {:reply, state.membership, state}
  end

  @impl true
  def handle_cast({:heartbeat, from_node}, state) do
    state = %{state |
      last_heartbeat: FailureDetection.record_heartbeat(state.last_heartbeat, from_node)
    }

    state = if not Membership.is_member?(state.membership, from_node) do
      add_member_and_notify(state, from_node)
    else
      state
    end

    {:noreply, state}
  end

  @impl true
  def handle_cast({:gossip, from_node, remote_membership}, state) do
    state = %{state |
      last_heartbeat: FailureDetection.record_heartbeat(state.last_heartbeat, from_node)
    }

    old_members = Membership.members(state.membership)
    merged = Membership.merge(state.membership, remote_membership)
    new_members = Membership.members(merged)

    state = %{state | membership: merged}

    added = new_members -- old_members
    if length(added) > 0 do
      Logger.info("#{state.node_id}: New members via gossip: #{inspect(added)}")
      notify_hash_ring_changes(added, [])
    end

    {:noreply, state}
  end

  @impl true
  def handle_info(:gossip_tick, state) do
    state = record_own_heartbeat(state)

    members = Membership.members(state.membership)
    Heartbeat.send_heartbeat(state.node_id, members)

    targets = Dissemination.gossip_to_random_peers(state.node_id, state.membership)

    if length(targets) > 0 do
      #Logger.debug("#{state.node_id}: Gossiped to #{inspect(targets)}")             #this debug is nice but adds clutter but tells us when the servers gossiped
    end

    schedule_gossip(state.gossip_interval)
    {:noreply, state}
  end

  @impl true
  def handle_info(:failure_check, state) do
    failed = FailureDetection.detect_failures(state.last_heartbeat, state.failure_timeout)

    state = if length(failed) > 0 do
      Logger.warning("#{state.node_id}: Detected failures: #{inspect(failed)}")

      new_membership = Enum.reduce(failed, state.membership, fn node, acc ->
        Membership.remove_member(acc, node)
      end)

      new_heartbeats = Enum.reduce(failed, state.last_heartbeat, fn node, acc ->
        FailureDetection.remove_node(acc, node)
      end)

      notify_hash_ring_changes([], failed)

      %{state |
        membership: new_membership,
        last_heartbeat: new_heartbeats
      }
    else
      state
    end

    schedule_failure_check(state.failure_timeout)
    {:noreply, state}
  end

  defp via(node_id), do: {:via, Registry, {Cloud.Registry, {:gossip_manager, node_id}}}

  defp add_member_and_notify(state, new_node) do
    new_membership = Membership.add_member(
      state.membership,
      new_node,
      state.node_id,
      state.counter
    )

    Logger.info("#{state.node_id}: Added new member #{new_node}")
    notify_hash_ring_changes([new_node], [])

    %{state |
      membership: new_membership,
      counter: state.counter + 1
    }
  end

  defp record_own_heartbeat(state) do
    %{state |
      last_heartbeat: FailureDetection.record_heartbeat(state.last_heartbeat, state.node_id)
    }
  end

  defp contact_seeds(state) do
    Enum.each(state.seed_nodes, fn seed ->
      if seed != state.node_id do
        try do
          GenServer.cast(
            {:via, Registry, {Cloud.Registry, {:gossip_manager, seed}}},
            {:gossip, state.node_id, state.membership}
          )
        catch
          :exit, _ -> :ok
        end
      end
    end)
  end

  defp notify_hash_ring_changes(added, removed) do
    Enum.each(added, fn node ->
      Cloud.HashRingManager.add_server(node)
    end)

    Enum.each(removed, fn node ->
      Cloud.HashRingManager.remove_server(node)
    end)
  end

  defp schedule_gossip(interval) do
    Process.send_after(self(), :gossip_tick, interval)
  end

  defp schedule_failure_check(timeout) do
    Process.send_after(self(), :failure_check, div(timeout, 2))
  end
end
