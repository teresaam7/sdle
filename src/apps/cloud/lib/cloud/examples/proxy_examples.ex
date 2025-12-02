defmodule Cloud.ProxyExamples do
  @moduledoc """
  Exemplos de uso do sistema de Proxy com replicação e quorum.
  """

  require Logger

  @doc """
  Exemplo 1: Criar uma lista através de um proxy.
  """
  def example_create_list do
    Logger.info("=== Example 1: Create List via Proxy ===")

    # Seleciona um proxy aleatório
    proxy_id = Cloud.Proxy.Supervisor.random_proxy()
    Logger.info("Using proxy: #{proxy_id}")

    # Cria uma nova lista
    list_id = "shopping_list_#{System.unique_integer([:positive])}"
    metadata = %{name: "My Shopping List"}

    case Cloud.Proxy.create_list(proxy_id, list_id, metadata) do
      {:ok, _list, nodes} ->
        Logger.info("✓ List created successfully!")
        Logger.info("  List ID: #{list_id}")
        Logger.info("  Replicated to nodes: #{inspect(nodes)}")
        {:ok, list_id}

      {:error, reason} ->
        Logger.error("✗ Failed to create list: #{inspect(reason)}")
        {:error, reason}
    end
  end

  @doc """
  Exemplo 2: Adicionar itens a uma lista através de proxy.
  """
  def example_add_items(list_id) do
    Logger.info("=== Example 2: Add Items via Proxy ===")

    proxy_id = Cloud.Proxy.Supervisor.random_proxy()
    Logger.info("Using proxy: #{proxy_id}")

    items = [
      %{name: "Milk", quantity: 2},
      %{name: "Bread", quantity: 1},
      %{name: "Eggs", quantity: 12}
    ]

    results =
      Enum.map(items, fn item ->
        case Cloud.Proxy.put(proxy_id, list_id, {:add_item, item}) do
          {:ok, nodes} ->
            Logger.info("✓ Added #{item.name} (replicated to: #{inspect(nodes)})")
            :ok

          {:error, reason} ->
            Logger.error("✗ Failed to add #{item.name}: #{inspect(reason)}")
            {:error, reason}
        end
      end)

    if Enum.all?(results, &(&1 == :ok)) do
      Logger.info("✓ All items added successfully!")
      :ok
    else
      Logger.warning("⚠ Some items failed to add")
      {:error, :partial_failure}
    end
  end

  @doc """
  Exemplo 3: Ler uma lista através de proxy (com quorum).
  """
  def example_read_list(list_id) do
    Logger.info("=== Example 3: Read List via Proxy (Quorum) ===")

    proxy_id = Cloud.Proxy.Supervisor.random_proxy()
    Logger.info("Using proxy: #{proxy_id}")

    case Cloud.Proxy.get(proxy_id, list_id) do
      {:ok, shopping_list} ->
        Logger.info("✓ List retrieved successfully!")
        Logger.info("  List: #{inspect(shopping_list)}")
        {:ok, shopping_list}

      {:error, reason} ->
        Logger.error("✗ Failed to read list: #{inspect(reason)}")
        {:error, reason}
    end
  end

  @doc """
  Exemplo 4: Verificar estatísticas dos proxies.
  """
  def example_proxy_stats do
    Logger.info("=== Example 4: Proxy Statistics ===")

    stats = Cloud.Proxy.Supervisor.stats()

    Enum.each(stats, fn {proxy_id, proxy_stats} ->
      Logger.info("Proxy #{proxy_id}:")

      if proxy_stats == :error do
        Logger.info("  Status: Error")
      else
        Logger.info("  Total requests: #{proxy_stats.total_requests}")
        Logger.info("  Successful: #{proxy_stats.successful_requests}")
        Logger.info("  Failed: #{proxy_stats.failed_requests}")
        Logger.info("  Creates: #{proxy_stats.create_count}")
        Logger.info("  Puts: #{proxy_stats.put_count}")
        Logger.info("  Gets: #{proxy_stats.get_count}")
      end

      Logger.info("")
    end)

    stats
  end

  @doc """
  Exemplo 5: Demonstrar hinted handoff (simulando falha de nó).
  """
  def example_hinted_handoff do
    Logger.info("=== Example 5: Hinted Handoff Demo ===")

    # Verifica estatísticas do hinted handoff
    stats = Cloud.Replication.HintedHandoff.stats()
    Logger.info("Hinted Handoff Stats:")
    Logger.info("  Total hints: #{stats.total_hints}")
    Logger.info("  By node: #{inspect(stats.by_node)}")

    if stats.oldest_hint do
      Logger.info("  Oldest hint: #{inspect(stats.oldest_hint)}")
    end

    stats
  end

  @doc """
  Exemplo completo: executa todos os exemplos em sequência.
  """
  def run_full_demo do
    Logger.info("========================================")
    Logger.info("    PROXY & REPLICATION DEMO")
    Logger.info("========================================\n")

    # Passo 1: Criar lista
    {:ok, list_id} = example_create_list()
    Process.sleep(1000)

    # Passo 2: Adicionar itens
    example_add_items(list_id)
    Process.sleep(1000)

    # Passo 3: Ler lista
    example_read_list(list_id)
    Process.sleep(1000)

    # Passo 4: Estatísticas dos proxies
    example_proxy_stats()
    Process.sleep(1000)

    # Passo 5: Hinted handoff
    example_hinted_handoff()

    Logger.info("\n========================================")
    Logger.info("    DEMO COMPLETED")
    Logger.info("========================================")

    :ok
  end
end
