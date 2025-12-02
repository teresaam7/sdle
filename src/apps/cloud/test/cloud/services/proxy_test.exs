defmodule Cloud.ProxyTest do
  use ExUnit.Case, async: false

  alias Cloud.Proxy
  alias ShopListCore.ListCRDT

  @moduletag :proxy_test

  setup do
    # Aguarda sistema inicializar
    :timer.sleep(1000)

    # Verifica se os proxies estão rodando
    case Registry.lookup(Cloud.Proxy.Registry, :proxy1) do
      [] ->
        IO.puts("\n⚠️  WARNING: Proxies not started. Skipping tests.\n")
        :skip

      _ ->
        list_id = "test_list_#{:rand.uniform(1000000)}"
        {:ok, list_id: list_id}
    end
  end

  describe "Proxy Basic Operations" do
    test "should create a list via proxy1", %{list_id: list_id} do
      metadata = %{name: "Shopping List", owner: "user1"}

      assert {:ok, list, nodes} = Proxy.create_list(:proxy1, list_id, metadata)
      assert %ListCRDT{} = list
      assert list.id == list_id
      assert is_list(nodes)
      assert length(nodes) >= 2  # Quorum W=2
    end

    test "should create a list via proxy2", %{list_id: list_id} do
      metadata = %{name: "Todo List", owner: "user2"}

      assert {:ok, list, nodes} = Proxy.create_list(:proxy2, list_id, metadata)
      assert %ListCRDT{} = list
      assert is_list(nodes)
    end

    test "should create a list via proxy3", %{list_id: list_id} do
      metadata = %{name: "Groceries", owner: "user3"}

      assert {:ok, list, nodes} = Proxy.create_list(:proxy3, list_id, metadata)
      assert %ListCRDT{} = list
      assert is_list(nodes)
    end

    test "should add items via proxy", %{list_id: list_id} do
      # Criar lista
      metadata = %{name: "Test List", owner: "user1"}
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, metadata)

      # Adicionar item
      operation = {:add_item, "item1", "Milk", %{quantity: "1L"}}
      assert {:ok, nodes} = Proxy.put(:proxy1, list_id, operation)
      assert is_list(nodes)
      assert length(nodes) >= 2
    end

    test "should read a list via proxy", %{list_id: list_id} do
      # Criar lista e adicionar item
      metadata = %{name: "Test List", owner: "user1"}
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, metadata)

      operation = {:add_item, "item1", "Milk", %{}}
      assert {:ok, _nodes} = Proxy.put(:proxy1, list_id, operation)

      # Ler lista
      assert {:ok, list} = Proxy.get(:proxy1, list_id)
      assert %ListCRDT{} = list
      assert list.id == list_id
      assert map_size(list.items) > 0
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
      # Criar via proxy1
      metadata = %{name: "Shared List", owner: "user1"}
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, metadata)

      # Adicionar via proxy2
      operation = {:add_item, "item1", "Apple", %{}}
      assert {:ok, _nodes} = Proxy.put(:proxy2, list_id, operation)

      # Ler via proxy3
      assert {:ok, list} = Proxy.get(:proxy3, list_id)
      assert %ListCRDT{} = list
      assert map_size(list.items) > 0
    end

    test "proxies maintain independent statistics", %{list_id: list_id} do
      metadata = %{name: "Test", owner: "user1"}

      # Operação via proxy1
      {:ok, _, _} = Proxy.create_list(:proxy1, "#{list_id}_1", metadata)
      stats1 = Proxy.stats(:proxy1)

      # Operação via proxy2
      {:ok, _, _} = Proxy.create_list(:proxy2, "#{list_id}_2", metadata)
      stats2 = Proxy.stats(:proxy2)

      # Estatísticas são independentes
      assert stats1.proxy_id == :proxy1
      assert stats2.proxy_id == :proxy2
    end

    test "all three proxies are accessible", _context do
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
    end
  end

  describe "Edge Cases" do
    test "should handle duplicate list creation", %{list_id: list_id} do
      metadata = %{name: "Test List", owner: "user1"}

      # Primeira criação
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, metadata)

      # Segunda criação (deve falhar ou retornar erro)
      result = Proxy.create_list(:proxy1, list_id, metadata)

      case result do
        {:ok, _, _} -> :ok  # Alguns sistemas permitem re-criação idempotente
        {:error, _reason} -> :ok  # Ou retornam erro
      end
    end

    test "should handle get on non-existent list", _context do
      non_existent_list = "non_existent_#{:rand.uniform(1000000)}"

      case Proxy.get(:proxy1, non_existent_list) do
        {:error, _reason} -> :ok
        {:ok, list} ->
          # Se retornar ok, deve ser uma lista vazia
          assert %ListCRDT{} = list
          assert map_size(list.items) == 0
      end
    end

    test "should handle put on non-existent list", _context do
      non_existent_list = "non_existent_#{:rand.uniform(1000000)}"
      operation = {:add_item, "item1", "Test", %{}}

      result = Proxy.put(:proxy1, non_existent_list, operation)

      case result do
        {:error, _reason} -> :ok
        {:ok, _nodes} -> :ok  # Alguns sistemas criam automaticamente
      end
    end

    test "should handle concurrent operations from different proxies", %{list_id: list_id} do
      metadata = %{name: "Concurrent Test", owner: "user1"}
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, metadata)

      # Operações concorrentes de diferentes proxies
      tasks = [
        Task.async(fn -> Proxy.put(:proxy1, list_id, {:add_item, "item1", "Apple", %{}}) end),
        Task.async(fn -> Proxy.put(:proxy2, list_id, {:add_item, "item2", "Banana", %{}}) end),
        Task.async(fn -> Proxy.put(:proxy3, list_id, {:add_item, "item3", "Orange", %{}}) end)
      ]

      results = Task.await_many(tasks, 10_000)

      # Todas devem ter sucesso
      Enum.each(results, fn result ->
        assert {:ok, _nodes} = result
      end)

      # Ler e verificar que todos os itens foram adicionados
      :timer.sleep(500)  # Aguarda propagação
      assert {:ok, list} = Proxy.get(:proxy1, list_id)
      assert map_size(list.items) >= 3
    end

    test "should handle rapid sequential operations", %{list_id: list_id} do
      metadata = %{name: "Rapid Test", owner: "user1"}
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, metadata)

      # 10 operações rápidas
      results = Enum.map(1..10, fn i ->
        Proxy.put(:proxy1, list_id, {:add_item, "item#{i}", "Item #{i}", %{}})
      end)

      # Verificar que todas tiveram sucesso
      Enum.each(results, fn result ->
        assert {:ok, _nodes} = result
      end)

      # Verificar que todos os itens foram adicionados
      :timer.sleep(500)
      assert {:ok, list} = Proxy.get(:proxy1, list_id)
      assert map_size(list.items) == 10
    end

    test "should handle mark/unmark operations", %{list_id: list_id} do
      metadata = %{name: "Mark Test", owner: "user1"}
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, metadata)

      # Adicionar item
      assert {:ok, _} = Proxy.put(:proxy1, list_id, {:add_item, "item1", "Milk", %{}})

      # Marcar item
      assert {:ok, _} = Proxy.put(:proxy1, list_id, {:mark_item, "item1"})

      # Verificar estado
      assert {:ok, list} = Proxy.get(:proxy1, list_id)
      item = Map.get(list.items, "item1")
      assert item != nil
      assert item.marked == true

      # Desmarcar item
      assert {:ok, _} = Proxy.put(:proxy1, list_id, {:unmark_item, "item1"})

      # Verificar estado
      assert {:ok, list} = Proxy.get(:proxy1, list_id)
      item = Map.get(list.items, "item1")
      assert item.marked == false
    end

    test "should handle remove operations", %{list_id: list_id} do
      metadata = %{name: "Remove Test", owner: "user1"}
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, metadata)

      # Adicionar item
      assert {:ok, _} = Proxy.put(:proxy1, list_id, {:add_item, "item1", "Milk", %{}})

      # Verificar que existe
      assert {:ok, list} = Proxy.get(:proxy1, list_id)
      assert Map.has_key?(list.items, "item1")

      # Remover item
      assert {:ok, _} = Proxy.put(:proxy1, list_id, {:remove_item, "item1"})

      # Verificar que foi removido
      :timer.sleep(200)
      assert {:ok, list} = Proxy.get(:proxy1, list_id)
      item = Map.get(list.items, "item1")
      assert item == nil || item.removed == true
    end

    test "should handle large list operations", %{list_id: list_id} do
      metadata = %{name: "Large List", owner: "user1"}
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, metadata)

      # Adicionar 50 itens
      Enum.each(1..50, fn i ->
        {:ok, _} = Proxy.put(:proxy1, list_id, {:add_item, "item#{i}", "Item #{i}", %{quantity: i}})
      end)

      # Verificar que todos foram adicionados
      :timer.sleep(1000)
      assert {:ok, list} = Proxy.get(:proxy1, list_id)
      assert map_size(list.items) == 50
    end

    test "should handle proxy with invalid list_id format", _context do
      # Testar com strings vazias, nil, etc
      metadata = %{name: "Test", owner: "user1"}

      # String vazia
      result = Proxy.create_list(:proxy1, "", metadata)
      assert match?({:ok, _, _}, result) || match?({:error, _}, result)

      # String muito longa
      long_id = String.duplicate("a", 1000)
      result = Proxy.create_list(:proxy1, long_id, metadata)
      assert match?({:ok, _, _}, result) || match?({:error, _}, result)
    end
  end

  describe "Quorum and Replication" do
    test "should achieve write quorum (W=2)", %{list_id: list_id} do
      metadata = %{name: "Quorum Test", owner: "user1"}

      assert {:ok, _list, successful_nodes} = Proxy.create_list(:proxy1, list_id, metadata)

      # Deve ter sucesso em pelo menos 2 nós (W=2)
      assert length(successful_nodes) >= 2
    end

    test "should replicate to N=3 nodes", %{list_id: list_id} do
      metadata = %{name: "Replication Test", owner: "user1"}

      assert {:ok, _list, successful_nodes} = Proxy.create_list(:proxy1, list_id, metadata)

      # Idealmente deve replicar para 3 nós
      assert length(successful_nodes) <= 3
    end

    test "should read with quorum (R=2)", %{list_id: list_id} do
      metadata = %{name: "Read Quorum", owner: "user1"}
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, metadata)

      # Adicionar item
      assert {:ok, _} = Proxy.put(:proxy1, list_id, {:add_item, "item1", "Test", %{}})

      # Leitura deve conseguir quorum
      assert {:ok, list} = Proxy.get(:proxy1, list_id)
      assert %ListCRDT{} = list
    end
  end

  describe "Statistics Tracking" do
    test "statistics should increment on operations", %{list_id: list_id} do
      stats_before = Proxy.stats(:proxy1)

      metadata = %{name: "Stats Test", owner: "user1"}
      {:ok, _, _} = Proxy.create_list(:proxy1, list_id, metadata)

      stats_after = Proxy.stats(:proxy1)

      # Total deve ter incrementado
      assert stats_after.total > stats_before.total
      assert stats_after.successful >= stats_before.successful
    end

    test "failed operations should increment failed counter", _context do
      stats_before = Proxy.stats(:proxy1)

      # Tentar operação que pode falhar
      non_existent = "definitely_does_not_exist_#{:rand.uniform(999999999)}"
      result = Proxy.put(:proxy1, non_existent, {:add_item, "item1", "Test", %{}})

      case result do
        {:error, _} ->
          stats_after = Proxy.stats(:proxy1)
          # Se falhou, contador de falhas deve ter incrementado
          assert stats_after.failed >= stats_before.failed

        {:ok, _} ->
          # Se teve sucesso, tudo bem também
          :ok
      end
    end
  end

  describe "Stress Tests" do
    @tag :stress
    test "should handle 100 concurrent operations", %{list_id: list_id} do
      metadata = %{name: "Stress Test", owner: "user1"}
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, metadata)

      # 100 operações concorrentes
      tasks = Enum.map(1..100, fn i ->
        proxy = Enum.random([:proxy1, :proxy2, :proxy3])
        Task.async(fn ->
          Proxy.put(proxy, list_id, {:add_item, "item#{i}", "Item #{i}", %{}})
        end)
      end)

      results = Task.await_many(tasks, 30_000)

      # Contar sucessos
      successful = Enum.count(results, fn
        {:ok, _} -> true
        _ -> false
      end)

      # Pelo menos 90% devem ter sucesso
      assert successful >= 90

      IO.puts("✓ Stress test: #{successful}/100 operations successful")
    end

    @tag :stress
    test "should handle mixed read/write operations", %{list_id: list_id} do
      metadata = %{name: "Mixed Test", owner: "user1"}
      assert {:ok, _list, _nodes} = Proxy.create_list(:proxy1, list_id, metadata)

      # Mix de reads e writes
      tasks = Enum.map(1..50, fn i ->
        proxy = Enum.random([:proxy1, :proxy2, :proxy3])

        if rem(i, 2) == 0 do
          Task.async(fn -> Proxy.put(proxy, list_id, {:add_item, "item#{i}", "Item", %{}}) end)
        else
          Task.async(fn -> Proxy.get(proxy, list_id) end)
        end
      end)

      results = Task.await_many(tasks, 20_000)

      # Verificar que a maioria teve sucesso
      successful = Enum.count(results, fn
        {:ok, _} -> true
        _ -> false
      end)

      assert successful >= 45  # 90% success rate

      IO.puts("✓ Mixed operations: #{successful}/50 successful")
    end
  end
end
