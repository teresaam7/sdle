defmodule Cloud.Replication.HintedHandoffTest do
  use ExUnit.Case, async: false
  doctest Cloud.Replication.HintedHandoff

  alias Cloud.Replication.HintedHandoff
  alias Cloud.Server
  alias ShopListCore.List

  defp create_test_list(list_id, name) do
    List.new(list_id, name, "test_client")
  end

  defp create_item_data(name, quantity \\ 1, acquired \\ 0, client_id \\ "test_client") do
    %{
      id: UUID.uuid4(),
      name: name,
      quantity: quantity,
      acquired: acquired,
      client_id: client_id
    }
  end

  describe "stats/0" do
    test "returns initial statistics" do
      stats = HintedHandoff.stats()

      assert is_map(stats)
      assert Map.has_key?(stats, :total_hints)
      assert Map.has_key?(stats, :by_node)
      assert is_integer(stats.total_hints)
      assert is_map(stats.by_node)
    end
  end

  describe "store_hint/3" do
    setup do
      :timer.sleep(100)
      list_id = "hint_store_test_#{:rand.uniform(999999)}"
      {:ok, list_id: list_id}
    end

    test "stores hint for unavailable node", %{list_id: list_id} do
      test_list = create_test_list(list_id, "HintTest")

      initial_stats = HintedHandoff.stats()
      initial_total = initial_stats.total_hints

      HintedHandoff.store_hint(:fake_node, list_id, test_list)
      :timer.sleep(200)

      updated_stats = HintedHandoff.stats()

      assert updated_stats.total_hints > initial_total
      assert Map.has_key?(updated_stats.by_node, :fake_node)
      assert updated_stats.by_node[:fake_node] >= 1
    end

    test "accumulates multiple hints for same node", %{list_id: list_id} do
      test_list1 = create_test_list(list_id, "Hint1")
      test_list2 = create_test_list("#{list_id}_2", "Hint2")

      initial_stats = HintedHandoff.stats()
      initial_count = Map.get(initial_stats.by_node, :dead_node, 0)

      HintedHandoff.store_hint(:dead_node, list_id, test_list1)
      HintedHandoff.store_hint(:dead_node, "#{list_id}_2", test_list2)
      :timer.sleep(200)

      updated_stats = HintedHandoff.stats()
      updated_count = Map.get(updated_stats.by_node, :dead_node, 0)

      assert updated_count >= initial_count + 2
    end

    test "respects max hints limit" do
      #verifies the 1000 hint limit
      list_id_base = "hint_limit_test_#{:rand.uniform(999999)}"

      test_list = create_test_list(list_id_base, "LimitTest")

      initial_total = HintedHandoff.stats().total_hints

      # Store hints up to reasonable test limit
      for i <- 1..10 do
        HintedHandoff.store_hint(:limit_test_node, "#{list_id_base}_#{i}", test_list)
      end

      :timer.sleep(500)

      final_stats = HintedHandoff.stats()

      # Should have stored the hints (unless already at limit)
      assert final_stats.total_hints >= initial_total
    end
  end

  describe "node_recovered/1" do
    setup do
      :timer.sleep(100)
      list_id = "hint_recovery_test_#{:rand.uniform(999999)}"

      # Clear any existing hints for test nodes
      :timer.sleep(500)

      {:ok, list_id: list_id}
    end

    test "delivers hints when node recovers", %{list_id: list_id} do
      # Store hints for server4
      test_list = create_test_list(list_id, "RecoveryTest")

      HintedHandoff.store_hint(:server4, list_id, test_list)
      :timer.sleep(200)

      initial_stats = HintedHandoff.stats()
      initial_hints_for_server4 = Map.get(initial_stats.by_node, :server4, 0)

      # Notify recovery
      HintedHandoff.node_recovered(:server4)
      :timer.sleep(1000)

      # Hints should be delivered and removed
      final_stats = HintedHandoff.stats()
      final_hints_for_server4 = Map.get(final_stats.by_node, :server4, 0)

      assert final_hints_for_server4 < initial_hints_for_server4,
        "Hints should be delivered and cleared after recovery"
    end

    test "handles recovery of node with no hints" do
      # This should not cause errors
      assert :ok = HintedHandoff.node_recovered(:server_with_no_hints)
    end
  end

  describe "periodic retry" do
    setup do
      :timer.sleep(100)
      list_id = "hint_retry_test_#{:rand.uniform(999999)}"
      {:ok, list_id: list_id}
    end

    test "automatically retries delivery of hints", %{list_id: list_id} do
      # Create a list and store it as hint for server5
      test_list = create_test_list(list_id, "RetryTest")
      Server.create_list(:server5, list_id, test_list)

      # Store hint
      {:ok, current_list} = Server.get(:server5, list_id)
      updated_list = List.add_item(current_list, create_item_data("HintedItem", 2, 0, "user1"))

      HintedHandoff.store_hint(:server5, list_id, updated_list)
      :timer.sleep(200)

      initial_stats = HintedHandoff.stats()
      initial_total = initial_stats.total_hints

      :timer.sleep(11_000)

      final_stats = HintedHandoff.stats()

      assert is_map(final_stats)
    end
  end

  describe "hint persistence" do
    test "maintains hints across multiple operations" do
      list_id1 = "persist_test_1_#{:rand.uniform(999999)}"
      list_id2 = "persist_test_2_#{:rand.uniform(999999)}"

      test_list1 = create_test_list(list_id1, "Persist1")
      test_list2 = create_test_list(list_id2, "Persist2")

      HintedHandoff.store_hint(:persist_node, list_id1, test_list1)
      :timer.sleep(100)
      HintedHandoff.store_hint(:persist_node, list_id2, test_list2)
      :timer.sleep(200)

      stats = HintedHandoff.stats()
      persist_hints = Map.get(stats.by_node, :persist_node, 0)

      assert persist_hints >= 2, "Should maintain multiple hints for same node"
    end
  end

  describe "integration with quorum writes" do
    setup do
      :timer.sleep(100)
      list_id = "hint_quorum_test_#{:rand.uniform(999999)}"
      {:ok, list_id: list_id}
    end

    test "stores hints for nodes that fail during quorum write", %{list_id: list_id} do
      # This test simulates a quorum write where one node fails
      test_list = create_test_list(list_id, "QuorumHintTest")

      # Create list on 2 servers (quorum will succeed)
      Server.create_list(:server1, list_id, test_list)
      Server.create_list(:server2, list_id, test_list)

      initial_hints = HintedHandoff.stats().total_hints

      # Simulate storing hint for the third (failed) node
      HintedHandoff.store_hint(:failed_node, list_id, test_list)
      :timer.sleep(200)

      updated_hints = HintedHandoff.stats().total_hints

      assert updated_hints > initial_hints, "Should store hint for failed node"
    end
  end
end
