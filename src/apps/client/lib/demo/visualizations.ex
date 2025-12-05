defmodule Demo.Visualizations do
  @moduledoc """
  ASCII art visualizations of system architecture and topology.
  """

  alias Demo.Menus

  def menu do
    Menus.display_visualizations_menu()

    choice = IO.gets("\nSelect option: ") |> String.trim()

    case choice do
      "1" -> hash_ring()
      "2" -> replication()
      "3" -> data_flow()
      "4" -> architecture()
      "5" -> :main_menu
      _ ->
        IO.puts("Invalid option")
        menu()
    end
  end

  defp hash_ring do
    IO.puts("\n")
    IO.puts("        ╔════════════════════════════════════╗")
    IO.puts("        ║    HASH RING VISUALIZATION         ║")
    IO.puts("        ╚════════════════════════════════════╝")
    IO.puts("")
    IO.puts("                   server1_1")
    IO.puts("                      ○")
    IO.puts("        server5_3  ○     ○  server2_1")
    IO.puts("                  ○       ○")
    IO.puts("     server5_2  ○           ○  server2_2")
    IO.puts("               ○             ○")
    IO.puts("   server5_1 ○                 ○ server2_3")
    IO.puts("            ○                   ○")
    IO.puts("           ○         RING        ○")
    IO.puts("            ○                   ○")
    IO.puts("   server4_3 ○                 ○ server3_1")
    IO.puts("               ○             ○")
    IO.puts("     server4_2  ○           ○  server3_2")
    IO.puts("                  ○       ○")
    IO.puts("        server4_1  ○     ○  server3_3")
    IO.puts("                      ○")
    IO.puts("                   server1_2")
    IO.puts("")
    IO.puts("  • Each server has 3 virtual nodes")
    IO.puts("  • Data distributed via consistent hashing")
    IO.puts("  • N=3 replication to consecutive nodes")

    IO.gets("\nPress Enter to continue...")
    menu()
  end

  defp replication do
    IO.puts("\n")
    IO.puts("    ╔═══════════════════════════════════════════════════╗")
    IO.puts("    ║       REPLICATION TOPOLOGY (N=3, W=2, R=2)        ║")
    IO.puts("    ╚═══════════════════════════════════════════════════╝")
    IO.puts("")
    IO.puts("              Client")
    IO.puts("                │")
    IO.puts("                ▼")
    IO.puts("              Proxy")
    IO.puts("                │")
    IO.puts("       ┌────────┼────────┐")
    IO.puts("       ▼        ▼        ▼")
    IO.puts("    Server1  Server2  Server3")
    IO.puts("    (Primary) (Replica) (Replica)")
    IO.puts("       │        │        │")
    IO.puts("       └────────┼────────┘")
    IO.puts("                │")
    IO.puts("         Quorum: W=2/3")
    IO.puts("")
    IO.puts("  Write succeeds when W=2 nodes acknowledge")
    IO.puts("  Read succeeds when R=2 nodes respond")
    IO.puts("  W + R > N ensures consistency")

    IO.gets("\nPress Enter to continue...")
    menu()
  end

  defp data_flow do
    IO.puts("\n")
    IO.puts("    ╔═══════════════════════════════════════════════════╗")
    IO.puts("    ║              DATA FLOW DIAGRAM                    ║")
    IO.puts("    ╚═══════════════════════════════════════════════════╝")
    IO.puts("")
    IO.puts("    1. Write Request:")
    IO.puts("       Client → Proxy → Hash Ring → Preference List")
    IO.puts("         → Quorum Write (W=2) → Success/Failure")
    IO.puts("         → Hinted Handoff (if node down)")
    IO.puts("")
    IO.puts("    2. Read Request:")
    IO.puts("       Client → Proxy → Hash Ring → Preference List")
    IO.puts("         → Quorum Read (R=2) → CRDT Merge")
    IO.puts("         → Read Repair (async)")
    IO.puts("")
    IO.puts("    3. Background Processes:")
    IO.puts("       • Gossip: Membership propagation (every 2s)")
    IO.puts("       • Anti-Entropy: Full sync (every 5min)")
    IO.puts("       • Hinted Handoff: Retry failed writes (every 10s)")

    IO.gets("\nPress Enter to continue...")
    menu()
  end

  defp architecture do
    IO.puts("\n")
    IO.puts("╔═══════════════════════════════════════════════════════════════╗")
    IO.puts("║                    SYSTEM ARCHITECTURE                        ║")
    IO.puts("╚═══════════════════════════════════════════════════════════════╝")
    IO.puts("")
    IO.puts("┌─────────────────────────────────────────────────────────────┐")
    IO.puts("│                        CLIENT LAYER                         │")
    IO.puts("│  ┌─────────┐  ┌─────────┐  ┌─────────┐                      │")
    IO.puts("│  │ Alice   │  │  Bob    │  │ Charlie │  (Local-First)       │")
    IO.puts("│  │ Manager │  │ Manager │  │ Manager │                      │")
    IO.puts("│  └────┬────┘  └────┬────┘  └────┬────┘                      │")
    IO.puts("│       │  ETS+CubDB  │            │                          │")
    IO.puts("└───────┼─────────────┼────────────┼──────────────────────────┘")
    IO.puts("        │             │            │")
    IO.puts("        └─────────────┴────────────┘")
    IO.puts("                      │")
    IO.puts("┌─────────────────────┼────────────────────────────────────────┐")
    IO.puts("│                     │     CLOUD LAYER                        │")
    IO.puts("│              ┌──────┴──────┐                                 │")
    IO.puts("│              │   Proxies   │  (Load Balancing)               │")
    IO.puts("│              │  1, 2, 3    │                                 │")
    IO.puts("│              └──────┬──────┘                                 │")
    IO.puts("│                     │                                        │")
    IO.puts("│    ┌────────────────┼────────────────┐                       │")
    IO.puts("│    │  ReplicationManager             │                       │")
    IO.puts("│    │  • Quorum (N=3, W=2, R=2)       │                       │")
    IO.puts("│    │  • Hinted Handoff               │                       │")
    IO.puts("│    └────────────────┬────────────────┘                       │")
    IO.puts("│                     │                                        │")
    IO.puts("│    ┌────────────────┴────────────────┐                       │")
    IO.puts("│    │        Hash Ring Manager        │                       │")
    IO.puts("│    │  (Consistent Hashing, 3 VNodes) │                       │")
    IO.puts("│    └────────────────┬────────────────┘                       │")
    IO.puts("│                     │                                        │")
    IO.puts("│    ┌────────────────┴────────────────┐                       │")
    IO.puts("│    ▼        ▼       ▼       ▼        ▼                       │")
    IO.puts("│ Server1  Server2 Server3 Server4  Server5                    │")
    IO.puts("│  ETS+    ETS+    ETS+    ETS+     ETS+                       │")
    IO.puts("│  CubDB   CubDB   CubDB   CubDB    CubDB                      │")
    IO.puts("│    │        │       │       │        │                       │")
    IO.puts("│    └────────┴───────┴───────┴────────┘                       │")
    IO.puts("│             │   Gossip Protocol  │                           │")
    IO.puts("│             └────────────────────┘                           │")
    IO.puts("│                  (Membership)                                │")
    IO.puts("│                                                              │")
    IO.puts("│    Background: Anti-Entropy (5min cycles)                    │")
    IO.puts("└──────────────────────────────────────────────────────────────┘")

    IO.gets("\nPress Enter to continue...")
    menu()
  end
end
