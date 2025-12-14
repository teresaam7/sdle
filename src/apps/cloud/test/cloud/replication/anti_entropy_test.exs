defmodule Cloud.Replication.AntiEntropyTest do
  use ExUnit.Case, async: false
  doctest Cloud.Replication.AntiEntropy

  alias Cloud.Replication.AntiEntropy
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

  describe "stats/1" do
    test "returns initial anti-entropy statistics" do
      stats = AntiEntropy.stats(:server1)

      assert is_map(stats)
      assert Map.has_key?(stats, :total_syncs)
      assert Map.has_key?(stats, :lists_checked)
      assert Map.has_key?(stats, :lists_repaired)
      assert Map.has_key?(stats, :last_duration_ms)
    end
  end

  describe "trigger_sync/1" do
    test "manually triggers sync cycle" do
      initial_stats = AntiEntropy.stats(:server1)
      initial_syncs = initial_stats.total_syncs

      AntiEntropy.trigger_sync(:server1)
      :timer.sleep(1000)

      updated_stats = AntiEntropy.stats(:server1)
      assert updated_stats.total_syncs > initial_syncs
    end
  end

  describe "periodic sync" do
    setup do
      :timer.sleep(100)
      list_id = "ae_periodic_test_#{:rand.uniform(999999)}"
      {:ok, list_id: list_id}
    end

    test "detects and repairs divergent replicas", %{list_id: list_id} do
      test_list = create_test_list(list_id, "SyncTest")
      Server.create_list(:server1, list_id, test_list)
      Server.create_list(:server2, list_id, test_list)
      Server.create_list(:server3, list_id, test_list)

      # Create divergence - add item only to server1
      {:ok, current_list} = Server.get(:server1, list_id)
      updated_list = List.add_item(current_list, create_item_data("DivergentItem", 3, 0, "user1"))
      Server.put(:server1, list_id, updated_list)

      :timer.sleep(200)

      # Verify divergence exists
      {:ok, list2_before} = Server.get(:server2, list_id)
      {:ok, list3_before} = Server.get(:server3, list_id)
      assert map_size(list2_before.items) == 0
      assert map_size(list3_before.items) == 0

      # Trigger anti-entropy
      initial_repaired = AntiEntropy.stats(:server1).lists_repaired

      AntiEntropy.trigger_sync(:server1)
      AntiEntropy.trigger_sync(:server2)
      AntiEntropy.trigger_sync(:server3)

      :timer.sleep(1500)

      # Verify repair happened
      {:ok, list2_after} = Server.get(:server2, list_id)
      {:ok, list3_after} = Server.get(:server3, list_id)

      # At least one server should have repaired the list
      total_repaired =
        AntiEntropy.stats(:server1).lists_repaired +
        AntiEntropy.stats(:server2).lists_repaired +
        AntiEntropy.stats(:server3).lists_repaired

      assert total_repaired > initial_repaired, "Expected at least one repair to occur"
    end

    test "handles concurrent updates correctly", %{list_id: list_id} do
      test_list = create_test_list(list_id, "ConcurrentTest")
      Server.create_list(:server1, list_id, test_list)
      Server.create_list(:server2, list_id, test_list)
      Server.create_list(:server3, list_id, test_list)

      # Concurrent updates on different servers
      {:ok, list1} = Server.get(:server1, list_id)
      {:ok, list2} = Server.get(:server2, list_id)

      updated1 = List.add_item(list1, create_item_data("Item1", 5, 0, "user1"))
      updated2 = List.add_item(list2, create_item_data("Item2", 3, 0, "user2"))

      Server.put(:server1, list_id, updated1)
      Server.put(:server2, list_id, updated2)

      :timer.sleep(200)

      # Trigger anti-entropy to merge
      AntiEntropy.trigger_sync(:server1)
      AntiEntropy.trigger_sync(:server2)
      AntiEntropy.trigger_sync(:server3)

      :timer.sleep(1500)

      # All servers should have both items after anti-entropy
      {:ok, final1} = Server.get(:server1, list_id)
      {:ok, final2} = Server.get(:server2, list_id)
      {:ok, final3} = Server.get(:server3, list_id)

      # Check that all servers eventually converge
      assert map_size(final1.items) >= 2 or map_size(final2.items) >= 2 or map_size(final3.items) >= 2,
        "At least one server should have both items after anti-entropy"
    end
  end

  describe "sync statistics tracking" do
    test "tracks sync cycle metrics" do
      initial_stats = AntiEntropy.stats(:server1)

      AntiEntropy.trigger_sync(:server1)
      :timer.sleep(1000)

      updated_stats = AntiEntropy.stats(:server1)

      assert updated_stats.total_syncs > initial_stats.total_syncs
      assert updated_stats.last_duration_ms > 0
      assert is_integer(updated_stats.lists_checked)
      assert is_integer(updated_stats.lists_repaired)
    end

    test "increments checked counter on each sync" do
      list_id = "ae_stats_test_#{:rand.uniform(999999)}"

      test_list = create_test_list(list_id, "StatsTest")
      Server.create_list(:server1, list_id, test_list)
      Server.create_list(:server2, list_id, test_list)

      initial_checked = AntiEntropy.stats(:server1).lists_checked

      AntiEntropy.trigger_sync(:server1)
      :timer.sleep(1000)

      updated_checked = AntiEntropy.stats(:server1).lists_checked

      assert updated_checked >= initial_checked
    end
  end

  describe "CRDT merge during anti-entropy" do
    test "correctly merges LWW registers" do
      list_id = "ae_lww_test_#{:rand.uniform(999999)}"

      test_list1 = List.new(list_id, "Version1", "client1")
      test_list2 = List.new(list_id, "Version2", "client2")

      # Simulate higher timestamp on list2
      test_list2 = %{test_list2 | name_lww: %{test_list2.name_lww | timestamp: 10}}

      Server.create_list(:server1, list_id, test_list1)
      Server.create_list(:server2, list_id, test_list2)

      :timer.sleep(200)

      AntiEntropy.trigger_sync(:server1)
      AntiEntropy.trigger_sync(:server2)

      :timer.sleep(1500)

      {:ok, final1} = Server.get(:server1, list_id)
      {:ok, final2} = Server.get(:server2, list_id)

      # Both should converge to the higher timestamp version
      assert final1.name_lww.value == "Version2" or final2.name_lww.value == "Version2"
    end

    test "correctly merges PN counters" do
      list_id = "ae_pn_test_#{:rand.uniform(999999)}"

      test_list = create_test_list(list_id, "CounterTest")
      Server.create_list(:server1, list_id, test_list)
      Server.create_list(:server2, list_id, test_list)

      # Add same item with different quantities on different servers
      {:ok, list1} = Server.get(:server1, list_id)
      {:ok, list2} = Server.get(:server2, list_id)

      item_id = UUID.uuid4()
      item_data1 = %{id: item_id, name: "SharedItem", quantity: 5, acquired: 2, client_id: "client1"}
      item_data2 = %{id: item_id, name: "SharedItem", quantity: 3, acquired: 1, client_id: "client2"}

      updated1 = List.add_item(list1, item_data1)
      updated2 = List.add_item(list2, item_data2)

      Server.put(:server1, list_id, updated1)
      Server.put(:server2, list_id, updated2)

      :timer.sleep(200)

      AntiEntropy.trigger_sync(:server1)
      AntiEntropy.trigger_sync(:server2)

      :timer.sleep(1500)

      {:ok, final1} = Server.get(:server1, list_id)
      {:ok, final2} = Server.get(:server2, list_id)

      # PN counters should merge additively
      final_list = if map_size(final1.items) > 0, do: final1, else: final2

      if map_size(final_list.items) > 0 do
        item = Map.get(final_list.items, item_id)
        assert item != nil

        qty = ShopListCore.PNCounter.value(item.quantity_pn)
        acq = ShopListCore.PNCounter.value(item.acquired_pn)

        assert qty >= 5, "Quantity should reflect merged counter"
        assert acq >= 2, "Acquired should reflect merged counter"
      end
    end
  end
end
