defmodule Demo.Menus do
  @moduledoc """
  All menu display functions for the demo interface.
  """

  def display_main_menu do
    Demo.Options.display_status_banner()

    IO.puts("\n┌─────────────────────────────────────────────────────────┐")
    IO.puts("│                      MAIN MENU                          │")
    IO.puts("├─────────────────────────────────────────────────────────┤")
    IO.puts("│  1. Client Operations                                   │")
    IO.puts("│  2. System Monitoring                                   │")
    IO.puts("│  3. System Options                                      │")
    IO.puts("│  4. Visualizations                                      │")
    IO.puts("│  5. Exit                                                │")
    IO.puts("└─────────────────────────────────────────────────────────┘")
  end

  def display_client_menu(client_id) do
    auto_pull_status = Client.Manager.get_auto_pull_status()

    status_color = if auto_pull_status, do: IO.ANSI.magenta(), else: IO.ANSI.cyan()
    status_text = if auto_pull_status, do: "✓ ON ", else: "○ OFF"

    IO.puts("\n┌─────────────────────────────────────────────────────────┐")
    IO.puts("│                   CLIENT OPERATIONS                     │")
    IO.puts("│  Client: #{String.pad_trailing(client_id, 46)} │")
    IO.puts("├─────────────────────────────────────────────────────────┤")
    IO.puts("│  1. Create Shopping List                                │")
    IO.puts("│  2. Get Local Shopping List                             │")
    IO.puts("│  3. Fetch Shopping List                                 │")
    IO.puts("│  #{status_color}4. Toggle Auto-Pull#{IO.ANSI.reset()} #{status_color}[#{status_text}#{status_color}]#{IO.ANSI.reset()}#{String.duplicate(" ", 27)} │")
    IO.puts("│  5. Back to Main Menu                                   │")
    IO.puts("└─────────────────────────────────────────────────────────┘")
  end

  def display_list_menu(list_id) do
    IO.puts("\n┌─────────────────────────────────────────────────────────┐")
    IO.puts("│               SHOPPING LIST OPERATIONS                  │")
    IO.puts("│  ID: #{String.pad_trailing(list_id, 50)} │")
    IO.puts("├─────────────────────────────────────────────────────────┤")
    IO.puts("│  1. Add Item                                            │")
    IO.puts("│  2. Update Item                                         │")
    IO.puts("│  3. Remove Item                                         │")
    IO.puts("│  4. View List                                           │")
    IO.puts("│  5. Sync List (manual)                                  │")
    IO.puts("│  6. Rename List                                         │")
    IO.puts("│  7. Back to Client Operations                           │")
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
      IO.puts("│  4. Manage Servers (Add/Remove)                         │")
      IO.puts("│  5. Back to Main Menu                                   │")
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
