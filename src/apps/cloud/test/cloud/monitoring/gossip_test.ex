defmodule Cloud.GossipProtocolTest do
  use ExUnit.Case, async: false

  alias Cloud.{GossipManager, Membership, FailureDetection}

  setup do
    Application.put_env(:cloud, :gossip,
      seed_nodes: [:test1],
      gossip_interval: 100,
      failure_timeout: 500
    )

    :ok
  end

  describe "Membership" do
    test "starts empty" do
      m = Membership.new()
      assert Membership.members(m) == []
    end

    test "adds and removes members" do
      m = Membership.new()
      m = Membership.add_member(m, :node1, :node1, 1)
      assert Membership.is_member?(m, :node1)

      m = Membership.remove_member(m, :node1)
      refute Membership.is_member?(m, :node1)
    end

    test "merges two memberships" do
      m1 = Membership.new() |> Membership.add_member(:node1, :node1, 1)
      m2 = Membership.new() |> Membership.add_member(:node2, :node2, 1)

      merged = Membership.merge(m1, m2)

      assert Membership.is_member?(merged, :node1)
      assert Membership.is_member?(merged, :node2)
    end
  end

  describe "FailureDetection" do
    test "tracks heartbeats" do
      fd = FailureDetection.new()
      fd = FailureDetection.record_heartbeat(fd, :node1)

      assert Map.has_key?(fd, :node1)
    end

    test "detects failures after timeout" do
      fd = FailureDetection.new()
      fd = FailureDetection.record_heartbeat(fd, :node1)

      Process.sleep(100)

      failed = FailureDetection.detect_failures(fd, 50)
      assert :node1 in failed
    end

    test "identifies alive nodes within timeout" do
      fd = FailureDetection.new()
      fd = FailureDetection.record_heartbeat(fd, :node1)

      alive = FailureDetection.alive_nodes(fd, 1000)
      assert :node1 in alive
    end
  end

  describe "GossipManager" do
    test "starts with self in membership" do
      {:ok, pid} = GossipManager.start_link(node_id: :test_gossip1)

      members = GossipManager.get_members(:test_gossip1)
      assert :test_gossip1 in members

      GenServer.stop(pid)
    end

    test "adds node on heartbeat from unknown node" do
      {:ok, pid} = GossipManager.start_link(node_id: :test_gossip2)

      GenServer.cast(pid, {:heartbeat, :test_unknown})
      Process.sleep(50)

      members = GossipManager.get_members(:test_gossip2)
      assert :test_unknown in members

      GenServer.stop(pid)
    end

    test "merges remote membership on gossip" do
      {:ok, pid1} = GossipManager.start_link(node_id: :test_gossip3)
      {:ok, pid2} = GossipManager.start_link(node_id: :test_gossip4)

      remote_membership = GossipManager.get_membership_state(:test_gossip4)
      GenServer.cast(pid1, {:gossip, :test_gossip4, remote_membership})
      Process.sleep(50)

      members = GossipManager.get_members(:test_gossip3)
      assert :test_gossip4 in members

      GenServer.stop(pid1)
      GenServer.stop(pid2)
    end

    test "removes failed nodes after timeout" do
      Application.put_env(:cloud, :gossip,
        seed_nodes: [:test_gossip5],
        gossip_interval: 50,
        failure_timeout: 200
      )

      {:ok, pid} = GossipManager.start_link(node_id: :test_gossip5)

      GenServer.cast(pid, {:heartbeat, :test_failing})
      Process.sleep(50)
      assert :test_failing in GossipManager.get_members(:test_gossip5)

      Process.sleep(300)

      members = GossipManager.get_members(:test_gossip5)
      refute :test_failing in members

      GenServer.stop(pid)
    end

    test "convergence across three nodes" do
      {:ok, pid1} = GossipManager.start_link(node_id: :test_gossip6)
      {:ok, pid2} = GossipManager.start_link(node_id: :test_gossip7)
      {:ok, pid3} = GossipManager.start_link(node_id: :test_gossip8)

      m2 = GossipManager.get_membership_state(:test_gossip7)
      m3 = GossipManager.get_membership_state(:test_gossip8)

      GenServer.cast(pid1, {:gossip, :test_gossip7, m2})
      GenServer.cast(pid2, {:gossip, :test_gossip8, m3})
      Process.sleep(100)

      GenServer.cast(pid1, {:gossip, :test_gossip8, GossipManager.get_membership_state(:test_gossip8)})
      Process.sleep(100)

      members1 = GossipManager.get_members(:test_gossip6)
      members2 = GossipManager.get_members(:test_gossip7)

      assert Enum.sort(members1) == [:test_gossip6, :test_gossip7, :test_gossip8]
      assert Enum.sort(members2) == [:test_gossip6, :test_gossip7, :test_gossip8]

      GenServer.stop(pid1)
      GenServer.stop(pid2)
      GenServer.stop(pid3)
    end
  end
end
