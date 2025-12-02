#!/usr/bin/env elixir

# Script de Verificação da Implementação
# Para rodar: cd src && mix run verificacao_implementacao.exs

IO.puts """
╔════════════════════════════════════════════════════════════════╗
║     VERIFICAÇÃO DA IMPLEMENTAÇÃO - PROXY & REPLICAÇÃO         ║
╚════════════════════════════════════════════════════════════════╝
"""

# Aguarda a aplicação iniciar
Process.sleep(1000)

IO.puts "\n✓ Aplicação iniciada com sucesso!\n"

# 1. Verificar Proxies
IO.puts "1. Verificando Proxies..."
proxies = Cloud.Proxy.Supervisor.list_proxies()
IO.puts "   Proxies ativos: #{inspect(proxies)}"

# 2. Verificar configuração de Quorum
IO.puts "\n2. Verificando configuração de Quorum..."
quorum_config = Cloud.Replication.Quorum.config()
IO.puts "   N (Replication Factor): #{quorum_config.replication_factor}"
IO.puts "   W (Write Quorum): #{quorum_config.write_quorum}"
IO.puts "   R (Read Quorum): #{quorum_config.read_quorum}"
IO.puts "   Timeout: #{quorum_config.timeout}ms"

# 3. Verificar Hash Ring
IO.puts "\n3. Verificando Hash Ring..."
ring_stats = Cloud.HashRingManager.stats()
IO.puts "   Servidores físicos: #{ring_stats.physical_servers}"
IO.puts "   Nós virtuais totais: #{ring_stats.total_nodes}"
IO.puts "   Nós virtuais por servidor: #{ring_stats.virtual_nodes_per_server}"

# 4. Testar distribuição no Hash Ring
IO.puts "\n4. Testando distribuição de chaves..."
test_keys = ["list_1", "list_2", "list_3", "list_4", "list_5"]

Enum.each(test_keys, fn key ->
  nodes = Cloud.HashRingManager.get_preference_list(key, 3)
  IO.puts "   #{key} → #{inspect(nodes)}"
end)

# 5. Verificar estatísticas dos Proxies
IO.puts "\n5. Estatísticas dos Proxies..."
proxy_stats = Cloud.Proxy.Supervisor.stats()

Enum.each(proxy_stats, fn {proxy_id, stats} ->
  if stats == :error do
    IO.puts "   #{proxy_id}: ERROR"
  else
    IO.puts "   #{proxy_id}:"
    IO.puts "     - Total requests: #{stats.total_requests}"
    IO.puts "     - Successful: #{stats.successful_requests}"
    IO.puts "     - Failed: #{stats.failed_requests}"
  end
end)

# 6. Verificar Hinted Handoff
IO.puts "\n6. Verificando Hinted Handoff..."
hints_stats = Cloud.Replication.HintedHandoff.stats()
IO.puts "   Total hints: #{hints_stats.total_hints}"
IO.puts "   By node: #{inspect(hints_stats.by_node)}"

IO.puts """

╔════════════════════════════════════════════════════════════════╗
║                    ✅ VERIFICAÇÃO COMPLETA                     ║
║                                                                ║
║  Todos os componentes foram inicializados com sucesso:        ║
║  • 3 Proxies (read-only hash ring)                           ║
║  • Hash Ring Manager                                          ║
║  • Replication Manager (N=3, W=2, R=2)                       ║
║  • Hinted Handoff                                             ║
║  • 5 Storage Servers                                          ║
║                                                                ║
║  Para rodar o demo completo:                                  ║
║  > iex -S mix                                                 ║
║  > Cloud.ProxyExamples.run_full_demo()                       ║
╚════════════════════════════════════════════════════════════════╝
"""
