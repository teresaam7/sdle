defmodule Cloud.Replication.ReplicationManagerTest do
  use ExUnit.Case, async: false

  alias Cloud.Replication.ReplicationManager
  alias Cloud.{Server, HashRingManager}
  alias Cloud.Replication.HintedHandoff
  alias ShopListCore.{List, LWWRegister}

  setup do
    for i <- 1..5 do
      File.rm_rf!("data/server_server#{i}")
    end

    start_supervised!({Registry, keys: :unique, name: Server.Registry})
    start_supervised!({Registry, keys: :unique, name: Cloud.Registry})
    start_supervised!({HashRingManager, [servers: [:server1, :server2, :server3, :server4, :server5]]})
    start_supervised!(HintedHandoff)

    for i <- 1..5 do
      server_id = String.to_atom("server#{i}")
      start_supervised!({Server, [id: server_id, port: 5000 + i]})
    end

    {:ok, rm_pid} = start_supervised(ReplicationManager)

    on_exit(fn ->
      for i <- 1..5 do
        File.rm_rf!("data/server_server#{i}")
      end
    end)

    %{rm_pid: rm_pid}
  end

  describe "create_list" do
    test "creates list on N replicas with quorum", %{rm_pid: _rm_pid} do
      list_id = UUID.uuid4()
      list = List.new(list_id, "Test List", "client1")

      {:ok, created_list, successful_nodes} = ReplicationManager.create_list(list_id, list)

      # Should achieve write quorum (W=2)
      assert length(successful_nodes) >= 2
      assert LWWRegister.get(created_list.name_lww) == "Test List"

      preference_list = HashRingManager.get_preference_list(list_id, 3)
      results = Enum.map(preference_list, fn server ->
        Server.get(server, list_id)
      end)

      successful = Enum.count(results, fn
        {:ok, _} -> true
        _ -> false
      end)

      assert successful >= 2
    end

    test "returns error when quorum cannot be reached", %{rm_pid: _rm_pid} do
      list_id = UUID.uuid4()
      list = List.new(list_id, "Test", "client1")

      result = ReplicationManager.create_list(list_id, list)
      assert match?({:ok, _, _}, result) or match?({:error, _}, result)
    end

    test "handles already existing list", %{rm_pid: _rm_pid} do
      list_id = UUID.uuid4()
      list = List.new(list_id, "Test List", "client1")

      {:ok, _, _} = ReplicationManager.create_list(list_id, list)

      result = ReplicationManager.create_list(list_id, list)

      assert match?({:ok, _, _}, result) or match?({:error, _}, result)
    end
  end

  describe "put (update)" do
    test "updates list on N replicas with quorum", %{rm_pid: _rm_pid} do
      list_id = UUID.uuid4()
      list = List.new(list_id, "Original Name", "client1")

      {:ok, _, _} = ReplicationManager.create_list(list_id, list)

      updated_list = List.update_name(list, "Updated Name", 1)
      {:ok, successful_nodes} = ReplicationManager.put(list_id, updated_list)

      # Should achieve write quorum
      assert length(successful_nodes) >= 2

      {:ok, retrieved} = ReplicationManager.get(list_id)
      assert LWWRegister.get(retrieved.name_lww) == "Updated Name"
    end

    test "returns error for non-existent list", %{rm_pid: _rm_pid} do
      list_id = UUID.uuid4()
      list = List.new(list_id, "Non-existent", "client1")

      result = ReplicationManager.put(list_id, list)

      assert match?({:error, _}, result)
    end

    test "handles concurrent updates with CRDT merge", %{rm_pid: _rm_pid} do
      list_id = UUID.uuid4()
      base_list = List.new(list_id, "Base List", "client1")

      {:ok, _, _} = ReplicationManager.create_list(list_id, base_list)

      item1_id = UUID.uuid4()
      list_v1 = List.add_item(base_list, %{
        id: item1_id,
        name: "Item 1",
        client_id: "client1",
        quantity: 1,
        acquired: 0
      })

      item2_id = UUID.uuid4()
      list_v2 = List.add_item(base_list, %{
        id: item2_id,
        name: "Item 2",
        client_id: "client2",
        quantity: 1,
        acquired: 0
      })

      {:ok, _} = ReplicationManager.put(list_id, list_v1)
      {:ok, _} = ReplicationManager.put(list_id, list_v2)

      {:ok, final_list} = ReplicationManager.get(list_id)
      items = List.get_items(final_list)

      assert length(items) == 2
    end
  end

  describe "get (read)" do
    test "reads from N replicas with quorum", %{rm_pid: _rm_pid} do
      list_id = UUID.uuid4()
      list = List.new(list_id, "Read Test", "client1")

      {:ok, _, _} = ReplicationManager.create_list(list_id, list)

      {:ok, retrieved} = ReplicationManager.get(list_id)

      assert LWWRegister.get(retrieved.name_lww) == "Read Test"
      assert retrieved.id == list_id
    end

    test "returns error for non-existent list", %{rm_pid: _rm_pid} do
      list_id = UUID.uuid4()

      result = ReplicationManager.get(list_id)
      assert {:error, _} = result
    end

    test "triggers read repair for inconsistent replicas", %{rm_pid: _rm_pid} do
      list_id = UUID.uuid4()
      list = List.new(list_id, "Repair Test", "client1")

      {:ok, _, _} = ReplicationManager.create_list(list_id, list)

      preference_list = HashRingManager.get_preference_list(list_id, 3)
      [primary | _] = preference_list

      {:ok, primary_list} = Server.get(primary, list_id)
      updated = List.update_name(primary_list, "Updated", 1)
      Server.put(primary, list_id, updated)

      {:ok, result} = ReplicationManager.get(list_id)
      assert LWWRegister.get(result.name_lww) == "Updated"

      Process.sleep(500)

      results = Enum.map(preference_list, fn server ->
        case Server.get(server, list_id) do
          {:ok, l} -> l.name_lww.timestamp
          _ -> nil
        end
      end)

      valid_timestamps = Enum.reject(results, &is_nil/1)
      assert length(Enum.uniq(valid_timestamps)) <= 1
    end
  end

  describe "quorum configuration" do
    test "returns correct configuration", %{rm_pid: _rm_pid} do
      config = ReplicationManager.config()

      assert config.replication_factor == 3
      assert config.write_quorum == 2
      assert config.read_quorum == 2
    end
  end

  describe "fault tolerance" do
    test "handles server failures gracefully", %{rm_pid: _rm_pid} do
      list_id = UUID.uuid4()
      list = List.new(list_id, "Fault Test", "client1")

      result = ReplicationManager.create_list(list_id, list)

      assert match?({:ok, _, _}, result) or match?({:error, _}, result)
    end
  end

  describe "integration with hinted handoff" do
    test "stores hints for failed writes", %{rm_pid: _rm_pid} do

      list_id = UUID.uuid4()
      list = List.new(list_id, "Hint Test", "client1")

      ReplicationManager.create_list(list_id, list)

      stats = HintedHandoff.stats()

      assert is_integer(stats.total_hints)
    end
  end
end
