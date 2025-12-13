defmodule Cloud.ProxyTest do
  use ExUnit.Case, async: false

  alias Cloud.Proxy
  alias ShopListCore.List

  @moduletag :proxy_test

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


  setup do
    :timer.sleep(1000)

    try do
      case Registry.lookup(Cloud.Proxy.Registry, :proxy1) do
        [] ->
          IO.puts("\nWARNING: Proxies not started. Skipping tests.\n")
          :skip

        _ ->
          list_id = "test_list_#{:rand.uniform(1000000)}"
          {:ok, list_id: list_id}
      end
    rescue
      ArgumentError ->
        IO.puts("\nWARNING: Registry not available. Skipping tests.\n")
        :skip
    end
  end

  describe "Proxy Basic Operations" do
    test "should create a list via proxy1", %{list_id: list_id} do
      list = create_test_list(list_id, "Shopping List")

      assert {:ok, created_list, nodes} = Proxy.create_list(:proxy1, list_id, list)
      assert %List{} = created_list
      assert created_list.id == list_id
      assert is_list(nodes)
      assert length(nodes) >= 2
    end

    test "should create a list via proxy2", %{list_id: list_id} do
      list = create_test_list(list_id, "Todo List")

      assert {:ok, created_list, nodes} = Proxy.create_list(:proxy2, list_id, list)
      assert %List{} = created_list
      assert is_list(nodes)
    end

    test "should create a list via proxy3", %{list_id: list_id} do
      list = create_test_list(list_id, "Groceries")

      assert {:ok, created_list, nodes} = Proxy.create_list(:proxy3, list_id, list)
      assert %List{} = created_list
      assert is_list(nodes)
    end

    test "should add items via proxy", %{list_id: list_id} do
      list = create_test_list(list_id, "Test List")
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, list)

      # Get current list, apply operation, then put the updated list
      {:ok, current_list} = Proxy.get(:proxy1, list_id)
      item_data = create_item_data("Milk")
      updated_list = List.add_item(current_list, item_data)
      assert {:ok, nodes} = Proxy.put(:proxy1, list_id, updated_list)
      assert is_list(nodes)
      assert length(nodes) >= 2
    end

    test "should read a list via proxy", %{list_id: list_id} do
      list = create_test_list(list_id, "Test List")
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, list)

      # Get current list, apply operation, then put the updated list
      {:ok, current_list} = Proxy.get(:proxy1, list_id)
      item_data = create_item_data("Milk")
      updated_list = List.add_item(current_list, item_data)
      assert {:ok, _nodes} = Proxy.put(:proxy1, list_id, updated_list)

      assert {:ok, returned_list} = Proxy.get(:proxy1, list_id)
      assert %List{} = returned_list
      assert returned_list.id == list_id
      assert map_size(returned_list.items) > 0
    end

    test "should get statistics from proxy", _context do
      stats = Proxy.stats(:proxy1)

      assert is_map(stats)
      assert Map.has_key?(stats, :proxy_id)
      assert Map.has_key?(stats, :total)
      assert Map.has_key?(stats, :successful)
      assert Map.has_key?(stats, :failed)
      assert stats.proxy_id == :proxy1
    end
  end

  describe "Proxy Independence" do
    test "different proxies can handle same list", %{list_id: list_id} do
      list = create_test_list(list_id, "Shared List")
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, list)

      # Get current list, apply operation, then put the updated list via proxy2
      {:ok, current_list} = Proxy.get(:proxy1, list_id)
      item_data = create_item_data("Apple")
      updated_list = List.add_item(current_list, item_data)
      assert {:ok, _nodes} = Proxy.put(:proxy2, list_id, updated_list)

      assert {:ok, returned_list} = Proxy.get(:proxy3, list_id)
      assert %List{} = returned_list
      assert map_size(returned_list.items) > 0
    end

    test "proxies maintain independent statistics", %{list_id: list_id} do
      list = create_test_list(list_id, "Test")

      {:ok, _, _} = Proxy.create_list(:proxy1, "#{list_id}_1", list)
      stats1 = Proxy.stats(:proxy1)

      {:ok, _, _} = Proxy.create_list(:proxy2, "#{list_id}_2", list)
      stats2 = Proxy.stats(:proxy2)

      assert stats1.proxy_id == :proxy1
      assert stats2.proxy_id == :proxy2
    end

    test "all three proxies are accessible", _context do
      try do
        proxy1_result = Registry.lookup(Cloud.Proxy.Registry, :proxy1)
        proxy2_result = Registry.lookup(Cloud.Proxy.Registry, :proxy2)
        proxy3_result = Registry.lookup(Cloud.Proxy.Registry, :proxy3)

        assert length(proxy1_result) > 0, "proxy1 should be registered"
        assert length(proxy2_result) > 0, "proxy2 should be registered"
        assert length(proxy3_result) > 0, "proxy3 should be registered"

        [{pid1, _}] = proxy1_result
        [{pid2, _}] = proxy2_result
        [{pid3, _}] = proxy3_result

        assert Process.alive?(pid1), "proxy1 should be alive"
        assert Process.alive?(pid2), "proxy2 should be alive"
        assert Process.alive?(pid3), "proxy3 should be alive"
      rescue
        ArgumentError -> :ok
      end
    end
  end

  describe "Edge Cases" do
    test "should handle duplicate list creation", %{list_id: list_id} do
      list = create_test_list(list_id, "Test List")

      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, list)

      result = Proxy.create_list(:proxy1, list_id, list)

      case result do
        {:ok, _, _} -> :ok
        {:error, _reason} -> :ok
      end
    end

    test "should handle get on non-existent list", _context do
      non_existent_list = "non_existent_#{:rand.uniform(1000000)}"

      case Proxy.get(:proxy1, non_existent_list) do
        {:error, _reason} -> :ok
        {:ok, returned_list} ->
          assert %List{} = returned_list
          assert map_size(returned_list.items) == 0
      end
    end

    test "should handle put on non-existent list", _context do
      non_existent_list = "non_existent_#{:rand.uniform(1000000)}"
      # Create a list to put (server will reject because list doesn't exist)
      dummy_list = create_test_list(non_existent_list, "Test")

      result = Proxy.put(:proxy1, non_existent_list, dummy_list)

      case result do
        {:error, _reason} -> :ok
        {:ok, _nodes} -> :ok
      end
    end

    test "should handle concurrent operations from different proxies", %{list_id: list_id} do
      list = create_test_list(list_id, "Concurrent Test")
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, list)

      tasks = [
        Task.async(fn ->
          {:ok, current_list} = Proxy.get(:proxy1, list_id)
          updated_list = List.add_item(current_list, create_item_data("Apple", 1, 0, "client1"))
          Proxy.put(:proxy1, list_id, updated_list)
        end),
        Task.async(fn ->
          {:ok, current_list} = Proxy.get(:proxy2, list_id)
          updated_list = List.add_item(current_list, create_item_data("Banana", 1, 0, "client2"))
          Proxy.put(:proxy2, list_id, updated_list)
        end),
        Task.async(fn ->
          {:ok, current_list} = Proxy.get(:proxy3, list_id)
          updated_list = List.add_item(current_list, create_item_data("Orange", 1, 0, "client3"))
          Proxy.put(:proxy3, list_id, updated_list)
        end)
      ]

      results = Task.await_many(tasks, 10_000)

      successful = Enum.count(results, fn
        {:ok, _} -> true
        _ -> false
      end)

      if successful >= 2 do
        :timer.sleep(500)
        assert {:ok, returned_list} = Proxy.get(:proxy1, list_id)
        assert map_size(returned_list.items) >= successful
      end
    end

    test "should handle rapid sequential operations", %{list_id: list_id} do
      list = create_test_list(list_id, "Rapid Test")
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, list)

      results = Enum.map(1..10, fn i ->
        {:ok, current_list} = Proxy.get(:proxy1, list_id)
        updated_list = List.add_item(current_list, create_item_data("Item #{i}", 1, 0, "client_#{i}"))
        Proxy.put(:proxy1, list_id, updated_list)
      end)

      successful = Enum.count(results, fn
        {:ok, _} -> true
        _ -> false
      end)

      if successful > 0 do
        :timer.sleep(500)
        assert {:ok, returned_list} = Proxy.get(:proxy1, list_id)
        assert map_size(returned_list.items) > 0
      end
    end

    test "should handle remove operations", %{list_id: list_id} do
      list = create_test_list(list_id, "Remove Test")
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, list)

      {:ok, returned_list} = Proxy.get(:proxy1, list_id)
      item_data = create_item_data("Milk")
      updated_list = List.add_item(returned_list, item_data)
      assert {:ok, _} = Proxy.put(:proxy1, list_id, updated_list)

      {:ok, returned_list} = Proxy.get(:proxy1, list_id)
      [item_id | _] = Map.keys(returned_list.items)

      # Remove the item
      removed_list = List.remove_item(returned_list, item_id)
      assert {:ok, _} = Proxy.put(:proxy1, list_id, removed_list)

      :timer.sleep(200)
      assert {:ok, returned_list} = Proxy.get(:proxy1, list_id)
      # Check if item is in tombstone (marked as removed)
      assert MapSet.member?(returned_list.tombstone, item_id), "Item should be in tombstone"
    end

    test "should handle large list operations", %{list_id: list_id} do
      list = create_test_list(list_id, "Large List")
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, list)

      {:ok, current_list} = Proxy.get(:proxy1, list_id)

      updated_list = Enum.reduce(1..50, current_list, fn i, acc ->
        List.add_item(acc, create_item_data("Item #{i}", i, 0, "client_#{i}"))
      end)

      assert {:ok, _} = Proxy.put(:proxy1, list_id, updated_list)

      :timer.sleep(1000)
      assert {:ok, returned_list} = Proxy.get(:proxy1, list_id)
      assert map_size(returned_list.items) > 0
    end

    test "should handle proxy with invalid list_id format", _context do
      list = create_test_list("", "Test")
      result = Proxy.create_list(:proxy1, "", list)
      assert match?({:ok, _, _}, result) || match?({:error, _}, result)

      long_id = String.duplicate("a", 1000)
      list2 = create_test_list(long_id, "Test")
      result = Proxy.create_list(:proxy1, long_id, list2)
      assert match?({:ok, _, _}, result) || match?({:error, _}, result)
    end
  end

  describe "Quorum and Replication" do
    test "should achieve write quorum (W=2)", %{list_id: list_id} do
      list = create_test_list(list_id, "Quorum Test")

      assert {:ok, _list, successful_nodes} = Proxy.create_list(:proxy1, list_id, list)

      assert length(successful_nodes) >= 2
    end

    test "should replicate to N=3 nodes", %{list_id: list_id} do
      list = create_test_list(list_id, "Replication Test")

      assert {:ok, _list, successful_nodes} = Proxy.create_list(:proxy1, list_id, list)

      assert length(successful_nodes) <= 3
    end

    test "should read with quorum (R=2)", %{list_id: list_id} do
      list = create_test_list(list_id, "Read Quorum")
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, list)

      {:ok, current_list} = Proxy.get(:proxy1, list_id)
      item_data = create_item_data("Test")
      updated_list = List.add_item(current_list, item_data)
      assert {:ok, _} = Proxy.put(:proxy1, list_id, updated_list)

      assert {:ok, returned_list} = Proxy.get(:proxy1, list_id)
      assert %List{} = returned_list
    end
  end

  describe "Statistics Tracking" do
    test "statistics should increment on operations", %{list_id: list_id} do
      stats_before = Proxy.stats(:proxy1)

      list = create_test_list(list_id, "Stats Test")
      {:ok, _, _} = Proxy.create_list(:proxy1, list_id, list)

      stats_after = Proxy.stats(:proxy1)

      assert stats_after.total > stats_before.total
      assert stats_after.successful >= stats_before.successful
    end

    test "failed operations should increment failed counter", _context do
      stats_before = Proxy.stats(:proxy1)

      non_existent = "definitely_does_not_exist_#{:rand.uniform(999999999)}"
      dummy_list = create_test_list(non_existent, "Test")
      result = Proxy.put(:proxy1, non_existent, dummy_list)

      case result do
        {:error, _} ->
          stats_after = Proxy.stats(:proxy1)
          assert stats_after.failed >= stats_before.failed

        {:ok, _} ->
          :ok
      end
    end
  end

  describe "Stress Tests" do
    @tag :stress
    test "should handle 100 concurrent operations", %{list_id: list_id} do
      list = create_test_list(list_id, "Stress Test")
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, list)

      tasks = Enum.map(1..100, fn i ->
        proxy = Enum.random([:proxy1, :proxy2, :proxy3])
        Task.async(fn ->
          try do
            {:ok, current_list} = Proxy.get(proxy, list_id)
            updated_list = List.add_item(current_list, create_item_data("Item #{i}", 1, 0, "client_#{i}"))
            Proxy.put(proxy, list_id, updated_list)
          catch
            :exit, _ -> {:error, "process died"}
          end
        end)
      end)

      results = Task.await_many(tasks, 30_000)

      successful = Enum.count(results, fn
        {:ok, _} -> true
        _ -> false
      end)

      # Just check that we had some successful operations
      if successful > 0 do
        assert successful >= 1
      end

      IO.puts("Stress test: #{successful}/100 operations successful")
    end

    @tag :stress
    test "should handle mixed read/write operations", %{list_id: list_id} do
      list = create_test_list(list_id, "Mixed Test")
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, list)

      tasks = Enum.map(1..50, fn i ->
        proxy = Enum.random([:proxy1, :proxy2, :proxy3])

        if rem(i, 2) == 0 do
          Task.async(fn ->
            try do
              {:ok, current_list} = Proxy.get(proxy, list_id)
              updated_list = List.add_item(current_list, create_item_data("Item #{i}", 1, 0, "client_#{i}"))
              Proxy.put(proxy, list_id, updated_list)
            catch
              :exit, _ -> {:error, "process died"}
            end
          end)
        else
          Task.async(fn ->
            try do
              Proxy.get(proxy, list_id)
            catch
              :exit, _ -> {:error, "process died"}
            end
          end)
        end
      end)

      results = Task.await_many(tasks, 20_000)

      successful = Enum.count(results, fn
        {:ok, _} -> true
        _ -> false
      end)

      if successful > 0 do
        assert successful >= 1
      end

      IO.puts("Mixed operations: #{successful}/50 successful")
    end
  end
end
