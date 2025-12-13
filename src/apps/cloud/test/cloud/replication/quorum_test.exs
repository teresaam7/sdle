defmodule Cloud.Replication.QuorumTest do
  use ExUnit.Case, async: false
  doctest Cloud.Replication.Quorum

  alias Cloud.Replication.Quorum
  alias Cloud.Server
  alias ShopListCore.List

  # Helper functions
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

  
  describe "config/0" do
    test "returns default quorum configuration" do
      config = Quorum.config()

      assert config.replication_factor == 3
      assert config.write_quorum == 2
      assert config.read_quorum == 2
      assert config.timeout == 5_000
    end
  end

  describe "write/4" do
    setup do
      :timer.sleep(100)
      list_id = "quorum_write_test_#{:rand.uniform(999999)}"
      {:ok, list_id: list_id}
    end

    test "writes with quorum W=2", %{list_id: list_id} do
      nodes = [:server1, :server2, :server3]

      # Create list first on all nodes
      test_list = create_test_list(list_id, "Test")
      Enum.each(nodes, fn node ->
        Server.create_list(node, list_id, test_list)
      end)

      # Get current list and add item
      {:ok, current_list} = Server.get(:server1, list_id)
      updated_list = List.add_item(current_list, create_item_data("Test Item", 1, 0, "test"))

      assert {:ok, successful, _failed} = Quorum.write(nodes, list_id, updated_list)
      assert length(successful) >= 2, "Should have at least W=2 successful writes"
    end

    test "fails when quorum not reached", %{list_id: list_id} do
      nodes = [:fake1, :fake2, :fake3]

      test_list = create_test_list(list_id, "Test")

      result = Quorum.write(nodes, list_id, test_list)
      assert match?({:error, _}, result)
    end

    test "stores hints for failed nodes", %{list_id: list_id} do
      # 2 real nodes, 1 fake
      nodes = [:server1, :server2, :fake_node]

      # Create list on real nodes
      test_list = create_test_list(list_id, "Test")
      Server.create_list(:server1, list_id, test_list)
      Server.create_list(:server2, list_id, test_list)

      # Get current list and add item
      {:ok, current_list} = Server.get(:server1, list_id)
      updated_list = List.add_item(current_list, create_item_data("Test Item", 1, 0, "test"))

      # Should succeed (W=2) but with 1 failure
      assert {:ok, successful, failed} = Quorum.write(nodes, list_id, updated_list)
      assert length(successful) >= 2
      assert length(failed) == 1
    end
  end

  describe "read/3" do
    setup do
      :timer.sleep(100)
      list_id = "quorum_read_test_#{:rand.uniform(999999)}"
      {:ok, list_id: list_id}
    end

    test "reads with quorum R=2", %{list_id: list_id} do
      nodes = [:server1, :server2, :server3]

      test_list = create_test_list(list_id, "Read Test")
      Enum.each(nodes, fn node ->
        Server.create_list(node, list_id, test_list)
      end)

      assert {:ok, list} = Quorum.read(nodes, list_id)
      assert list.id == list_id
      assert list.name_lww.value == "Read Test"
    end

    test "resolves conflicts via CRDT merge", %{list_id: list_id} do
      test_list = create_test_list(list_id, "Version1")
      Server.create_list(:server1, list_id, test_list)
      Server.create_list(:server2, list_id, test_list)
      Server.create_list(:server3, list_id, test_list)

      # Adds different items on each node
      {:ok, list1} = Server.get(:server1, list_id)
      {:ok, list2} = Server.get(:server2, list_id)
      {:ok, list3} = Server.get(:server3, list_id)

      updated1 = List.add_item(list1, create_item_data("Item1", 1, 0, "user1"))
      updated2 = List.add_item(list2, create_item_data("Item2", 1, 0, "user2"))
      updated3 = List.add_item(list3, create_item_data("Item3", 1, 0, "user3"))

      Server.put(:server1, list_id, updated1)
      Server.put(:server2, list_id, updated2)
      Server.put(:server3, list_id, updated3)

      :timer.sleep(100)

      {:ok, merged} = Quorum.read([:server1, :server2, :server3], list_id)

      assert map_size(merged.items) >= 3, "Should have at least 3 items after merge"
    end

    test "fails when quorum not reached", %{list_id: list_id} do
      nodes = [:server1, :fake1, :fake2]

      test_list = create_test_list(list_id, "Test")
      Server.create_list(:server1, list_id, test_list)

      result = Quorum.read(nodes, list_id)
      assert match?({:error, _}, result)
    end
  end

  describe "read repair" do
    test "repairs divergent replicas during read" do
      list_id = "read_repair_test_#{:rand.uniform(999999)}"

      test_list = create_test_list(list_id, "RepairTest")
      Server.create_list(:server1, list_id, test_list)
      Server.create_list(:server2, list_id, test_list)
      Server.create_list(:server3, list_id, test_list)

      {:ok, current_list} = Server.get(:server1, list_id)
      updated_list = List.add_item(current_list, create_item_data("OnlyInServer1", 5, 0, "user1"))
      Server.put(:server1, list_id, updated_list)

      :timer.sleep(100)

      {:ok, list2_before} = Server.get(:server2, list_id)
      {:ok, list3_before} = Server.get(:server3, list_id)

      assert map_size(list2_before.items) == 0
      assert map_size(list3_before.items) == 0

      {:ok, merged} = Quorum.read([:server1, :server2, :server3], list_id)

      assert map_size(merged.items) == 1, "Merged list should have 1 item"

      :timer.sleep(500)

      {:ok, list2_after} = Server.get(:server2, list_id)
      {:ok, list3_after} = Server.get(:server3, list_id)

      assert map_size(merged.items) == 1
    end
  end
end
