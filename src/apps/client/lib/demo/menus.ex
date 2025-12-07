defmodule Demo.Menus do
  @moduledoc """
  All menu display functions for the demo interface.
  """

  def display_main_menu do
    Demo.Options.display_status_banner()

    IO.puts("\n┌─────────────────────────────────────────────────────────┐")
    IO.puts("│                      MAIN MENU                          │")
    IO.puts("├─────────────────────────────────────────────────────────┤")
    IO.puts("│  1. Quick Demo (Automated)                              │")
    IO.puts("│  2. Client Operations                                   │")
    IO.puts("│  3. System Monitoring                                   │")
    IO.puts("│  4. System Options                                      │")
    IO.puts("│  5. Visualizations                                      │")
    IO.puts("│  6. Exit                                                │")
    IO.puts("└─────────────────────────────────────────────────────────┘")
  end

  def display_client_menu do
    IO.puts("\n┌─────────────────────────────────────────────────────────┐")
    IO.puts("│                  CLIENT OPERATIONS                      │")
    IO.puts("├─────────────────────────────────────────────────────────┤")
    IO.puts("│  1. Start Client                                        │")
    IO.puts("│  2. Create Shopping List                                │")
    IO.puts("│  3. Add Item to List                                    │")
    IO.puts("│  4. Remove Item from List                               │")
    IO.puts("│  5. Update Item                                         │")
    IO.puts("│  6. View List                                           │")
    IO.puts("│  7. Sync List                                           │")
    IO.puts("│  8. Back to Main Menu                                   │")
    IO.puts("└─────────────────────────────────────────────────────────┘")
  end

  def display_monitoring_menu do
    IO.puts("\n┌─────────────────────────────────────────────────────────┐")
    IO.puts("│                  SYSTEM MONITORING                      │")
    IO.puts("├─────────────────────────────────────────────────────────┤")
    IO.puts("│  1. Server Status                                       │")
    IO.puts("│  2. Proxy Status                                        │")
    IO.puts("│  3. Gossip Membership                                   │")
    IO.puts("│  4. Replication Stats                                   │")
    IO.puts("│  5. Anti-Entropy Status                                 │")
    IO.puts("│  6. Hinted Handoff Queue                                │")
    IO.puts("│  7. Hash Ring Distribution                              │")
    IO.puts("│  8. Live Monitor (Auto-refresh)                         │")
    IO.puts("│  9. Back to Main Menu                                   │")  
    IO.puts("└─────────────────────────────────────────────────────────┘")
  end

  def display_options_menu do
      IO.puts("┌─────────────────────────────────────────────────────────┐")
      IO.puts("│                    SYSTEM OPTIONS                       │")
      IO.puts("├─────────────────────────────────────────────────────────┤")
      IO.puts("│  1. Failure Injection (Kill/Revive Servers & Proxies)   │")
      IO.puts("│  2. Anti-Entropy Controls (Force Sync)                  │")
      IO.puts("│  3. Clear All & Restore System to Normal                │")
      IO.puts("│  4. Back to Main Menu                                   │")
      IO.puts("└─────────────────────────────────────────────────────────┘")
    end

  def display_visualizations_menu do
    IO.puts("\n┌─────────────────────────────────────────────────────────┐")
    IO.puts("│                   VISUALIZATIONS                        │")
    IO.puts("├─────────────────────────────────────────────────────────┤")
    IO.puts("│  1. Hash Ring Diagram                                   │")
    IO.puts("│  2. Replication Topology                                │")
    IO.puts("│  3. Data Flow Diagram                                   │")
    IO.puts("│  4. System Architecture                                 │")
    IO.puts("│  5. Back to Main Menu                                   │")
    IO.puts("└─────────────────────────────────────────────────────────┘")
  end
end
