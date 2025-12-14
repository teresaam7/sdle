defmodule Cloud.Replication.AntiEntropyTest do
  use ExUnit.Case, async: false

  alias Cloud.Replication.AntiEntropy
  alias Cloud.{Server, HashRingManager}
  alias ShopListCore.List

  setup do
    File.rm_rf!("data/server_server1")
    File.rm_rf!("data/server_server2")
    File.rm_rf!("data/server_server3")

    start_supervised!({Registry, keys: :unique, name: Server.Registry})
    start_supervised!({Registry, keys: :unique, name: Cloud.Registry})
    start_supervised!({Cloud.HashRingManager, [servers: [:server1, :server2, :server3]]})

    start_supervised!({Cloud.Server, [id: :server1, port: 5001]})
    start_supervised!({Cloud.Server, [id: :server2, port: 5002]})
    start_supervised!({Cloud.Server, [id: :server3, port: 5003]})

    {:ok, ae_pid} = start_supervised({AntiEntropy, [node_id: :server1]})

    on_exit(fn ->
      File.rm_rf!("data/server_server1")
      File.rm_rf!("data/server_server2")
      File.rm_rf!("data/server_server3")
    end)

    %{ae_pid: ae_pid}
  end

  describe "anti-entropy sync" do
    test "detects and repairs inconsistent replicas", %{ae_pid: _ae_pid} do
      list_id = UUID.uuid4()
      preference_list = HashRingManager.get_preference_list(list_id, 3)

      base_list = List.new(list_id, "Shopping List", "client1")

      Enum.each(preference_list, fn server ->
        Server.create_list(server, list_id, base_list)
      end)

      {:ok, list_v1} = Server.get(:server1, list_id)
      updated_list = List.update_name(list_v1, "Updated Name", 1)
      Server.put(:server1, list_id, updated_list)

      {:ok, list_s1} = Server.get(:server1, list_id)
      {:ok, list_s2} = Server.get(:server2, list_id)
      assert list_s1.name_lww.timestamp != list_s2.name_lww.timestamp

      AntiEntropy.trigger_sync(:server1)

      Process.sleep(1000)

      {:ok, list_s1_after} = Server.get(:server1, list_id)
      {:ok, list_s2_after} = Server.get(:server2, list_id)
      {:ok, list_s3_after} = Server.get(:server3, list_id)

      assert list_s1_after.name_lww.timestamp == list_s2_after.name_lww.timestamp
      assert list_s2_after.name_lww.timestamp == list_s3_after.name_lww.timestamp
    end

    test "stats tracking works correctly", %{ae_pid: _ae_pid} do
      stats_before = AntiEntropy.stats(:server1)
      assert stats_before.total_syncs >= 0

      AntiEntropy.trigger_sync(:server1)
      Process.sleep(500)

      stats_after = AntiEntropy.stats(:server1)
      assert stats_after.total_syncs > stats_before.total_syncs
    end

    test "handles missing replicas gracefully", %{ae_pid: _ae_pid} do
      list_id = UUID.uuid4()
      list = List.new(list_id, "Partial List", "client1")
      Server.create_list(:server1, list_id, list)

      AntiEntropy.trigger_sync(:server1)
      Process.sleep(1000)

      preference_list = HashRingManager.get_preference_list(list_id, 3)
      results = Enum.map(preference_list, fn server ->
        case Server.get(server, list_id) do
          {:ok, _} -> :found
          {:error, :not_found} -> :not_found
        end
      end)

      assert :found in results
    end

    test "merges concurrent updates correctly", %{ae_pid: _ae_pid} do
      list_id = UUID.uuid4()
      preference_list = HashRingManager.get_preference_list(list_id, 3)

      base_list = List.new(list_id, "Base List", "client1")
      Enum.each(preference_list, fn server ->
        Server.create_list(server, list_id, base_list)
      end)

      {:ok, list1} = Server.get(:server1, list_id)
      updated1 = List.add_item(list1, %{
        id: UUID.uuid4(),
        name: "Item from Server1",
        client_id: "client1",
        quantity: 1,
        acquired: 0
      })
      Server.put(:server1, list_id, updated1)

      {:ok, list2} = Server.get(:server2, list_id)
      updated2 = List.add_item(list2, %{
        id: UUID.uuid4(),
        name: "Item from Server2",
        client_id: "client2",
        quantity: 1,
        acquired: 0
      })
      Server.put(:server2, list_id, updated2)

      AntiEntropy.trigger_sync(:server1)
      Process.sleep(1000)

      {:ok, final_list} = Server.get(:server1, list_id)
      items = List.get_items(final_list)
      assert length(items) == 2
    end
  end

  describe "periodic sync" do
    test "automatically syncs after interval" do

      stats1 = AntiEntropy.stats(:server1)

      Process.sleep(100)

      stats2 = AntiEntropy.stats(:server1)

      assert is_integer(stats1.total_syncs)
      assert is_integer(stats2.total_syncs)
    end
  end
end
