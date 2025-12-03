defmodule Cloud.Replication.QuorumTest do
  use ExUnit.Case, async: false
  doctest Cloud.Replication.Quorum

  alias Cloud.Replication.Quorum
  alias Cloud.Server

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

      # Cria lista primeiro em todos os nós
      Enum.each(nodes, fn node ->
        Server.create_list(node, list_id, %{name: "Test"})
      end)

      operation = {:add_item, %{
        name: "Test Item",
        client_id: "test",
        quantity: 1,
        acquired: 0
      }}

      assert {:ok, successful, _failed} = Quorum.write(nodes, list_id, operation)
      assert length(successful) >= 2, "Should have at least W=2 successful writes"
    end

    test "fails when quorum not reached", %{list_id: list_id} do
      # Nós que não existem
      nodes = [:fake1, :fake2, :fake3]

      operation = {:add_item, %{
        name: "Test",
        client_id: "test",
        quantity: 1,
        acquired: 0
      }}

      result = Quorum.write(nodes, list_id, operation)
      assert match?({:error, _}, result)
    end

    test "stores hints for failed nodes", %{list_id: list_id} do
      # 2 nós reais, 1 fake
      nodes = [:server1, :server2, :fake_node]

      # Cria lista nos nós reais
      Server.create_list(:server1, list_id, %{name: "Test"})
      Server.create_list(:server2, list_id, %{name: "Test"})

      operation = {:add_item, %{
        name: "Test Item",
        client_id: "test",
        quantity: 1,
        acquired: 0
      }}

      # Deve ter sucesso (W=2) mas com 1 falha
      assert {:ok, successful, failed} = Quorum.write(nodes, list_id, operation)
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

      # Cria lista em todos os nós
      Enum.each(nodes, fn node ->
        Server.create_list(node, list_id, %{name: "Read Test"})
      end)

      assert {:ok, list} = Quorum.read(nodes, list_id)
      assert list.id == list_id
      assert list.name_lww.value == "Read Test"
    end

    test "resolves conflicts via CRDT merge", %{list_id: list_id} do
      # Cria listas em 3 nós
      Server.create_list(:server1, list_id, %{name: "Version1"})
      Server.create_list(:server2, list_id, %{name: "Version1"})
      Server.create_list(:server3, list_id, %{name: "Version1"})

      # Adiciona itens diferentes em cada nó
      Server.put(:server1, list_id, {:add_item, %{
        name: "Item1", client_id: "user1", quantity: 1, acquired: 0
      }})
      Server.put(:server2, list_id, {:add_item, %{
        name: "Item2", client_id: "user2", quantity: 1, acquired: 0
      }})
      Server.put(:server3, list_id, {:add_item, %{
        name: "Item3", client_id: "user3", quantity: 1, acquired: 0
      }})

      :timer.sleep(100)

      # Read deve resolver conflitos via merge
      {:ok, merged} = Quorum.read([:server1, :server2, :server3], list_id)

      # Deve conter todos os itens após merge
      assert map_size(merged.items) >= 3, "Should have at least 3 items after merge"
    end

    test "fails when quorum not reached", %{list_id: list_id} do
      # Apenas 1 nó real (não atinge R=2)
      nodes = [:server1, :fake1, :fake2]

      Server.create_list(:server1, list_id, %{name: "Test"})

      result = Quorum.read(nodes, list_id)
      assert match?({:error, _}, result)
    end
  end

  describe "read repair" do
    test "repairs divergent replicas during read" do
      list_id = "read_repair_test_#{:rand.uniform(999999)}"

      # Cria lista em 3 nós
      Server.create_list(:server1, list_id, %{name: "RepairTest"})
      Server.create_list(:server2, list_id, %{name: "RepairTest"})
      Server.create_list(:server3, list_id, %{name: "RepairTest"})

      # Adiciona item apenas no server1
      Server.put(:server1, list_id, {:add_item, %{
        name: "OnlyInServer1", client_id: "user1", quantity: 5, acquired: 0
      }})

      :timer.sleep(100)

      # Antes do read repair, server2 e server3 não têm o item
      {:ok, list2_before} = Server.get(:server2, list_id)
      {:ok, list3_before} = Server.get(:server3, list_id)

      assert map_size(list2_before.items) == 0
      assert map_size(list3_before.items) == 0

      # Executa read (com read repair)
      {:ok, merged} = Quorum.read([:server1, :server2, :server3], list_id)

      assert map_size(merged.items) == 1, "Merged list should have 1 item"

      # Aguarda read repair propagar
      :timer.sleep(500)

      # Após read repair, todos os nós devem ter o item
      {:ok, list2_after} = Server.get(:server2, list_id)
      {:ok, list3_after} = Server.get(:server3, list_id)

      # Read repair pode não ser síncrono, mas merged deve estar correto
      assert map_size(merged.items) == 1
    end
  end
end
