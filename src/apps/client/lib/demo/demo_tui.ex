defmodule Demo.TUI do
  @moduledoc """
  Main entry point for the Terminal User Interface demo system.
  """

  alias Demo.{Menus, QuickDemo, ClientOps, Monitoring, TestScenarios, Visualizations}

  def start do
    IO.puts("\n")
    IO.puts("═══════════════════════════════════════════════════════════")
    IO.puts("    DISTRIBUTED SHOPPING LIST - DEMO INTERFACE")
    IO.puts("═══════════════════════════════════════════════════════════")
    IO.puts("\nStarting cloud infrastructure...")

    Process.sleep(1000)

    main_menu()
  end

  def main_menu do
    Menus.display_main_menu()

    choice = IO.gets("\nSelect option: ") |> String.trim()

    case choice do
      "1" -> QuickDemo.run()
      "2" -> ClientOps.menu()
      "3" -> Monitoring.menu()
      "4" -> TestScenarios.menu()
      "5" -> Visualizations.menu()
      "6" -> exit_app()
      _ ->
        IO.puts("Invalid option")
        main_menu()
    end
  end

  defp exit_app do
    IO.puts("\n")
    IO.puts("╔═══════════════════════════════════════════════════════════╗")
    IO.puts("║             Thank you for using the system! :D            ║")
    IO.puts("║                    Shutting down...                       ║")
    IO.puts("╚═══════════════════════════════════════════════════════════╝")
    IO.puts("\n")

    System.halt(0)
  end
end
