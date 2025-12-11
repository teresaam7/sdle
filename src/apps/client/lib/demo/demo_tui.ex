defmodule Demo.TUI do
  @moduledoc """
  Interactive Terminal UI for demonstrating the distributed shopping list system.
  Main entry point for the demo interface.
  """

  alias Demo.{Menus, ClientOps, Monitoring, Options, Visualizations}

  def start(client_id) do
    Process.put(:client_id, client_id)

    IO.puts("\n")
    IO.puts("═══════════════════════════════════════════════════════════")
    IO.puts("    DISTRIBUTED SHOPPING LIST - DEMO INTERFACE")
    IO.puts("═══════════════════════════════════════════════════════════")
    IO.puts("\nChecking cloud infrastructure...")

    case Client.Manager.start_link(client_id: client_id) do
      {:ok, _} -> IO.puts("✓ Client initialized")
      {:error, {:already_started, _}} -> IO.puts("✓ Client already running")
      error -> IO.puts("⚠ Warning: #{inspect(error)}")
    end

    Process.sleep(500)

    case check_cloud_available() do
      :ok ->
        IO.puts("✓ Cloud infrastructure is ready")
        Process.sleep(500)
        main_menu(client_id)
      :error ->
        IO.puts("\n⚠ WARNING: Cloud servers are not available!")
        IO.puts("The demo will work in LOCAL-ONLY mode.")
        IO.puts("You can still create lists and add items, but syncing won't work.")
        IO.puts("\nTo start the cloud servers, run from the project root:")
        IO.puts("  cd /path/to/project/src")
        IO.puts("  iex -S mix")
        IO.puts("\nPress Enter to continue in local-only mode, or Ctrl+C to exit...")
        IO.gets("")
        main_menu(client_id)
    end
  end

  defp check_cloud_available do
    cloud_nodes = [
      :"cloud@127.0.0.1",
      :"cloud@localhost",
      :cloud@localhost
    ]

    Enum.reduce_while(cloud_nodes, :error, fn node, _acc ->
      try do
        case :rpc.call(node, :erlang, :node, []) do
          {:badrpc, _} -> {:cont, :error}
          _ -> {:halt, :ok}
        end
      catch
        _, _ -> {:cont, :error}
      end
    end)
  end

  def main_menu(client_id \\ nil) do
    client_id = client_id || Process.get(:client_id)
    Menus.display_main_menu()

    choice = IO.gets("\nSelect option: ") |> String.trim()

    case choice do
      "1" -> ClientOps.menu(client_id) |> handle_result(client_id)
      "2" -> Monitoring.menu() |> handle_result(client_id)
      "3" -> Options.menu() |> handle_result(client_id)
      "4" -> Visualizations.menu() |> handle_result(client_id)
      "5" -> exit_app()
      _ ->
        IO.puts("Invalid option")
        main_menu(client_id)
    end
  end

  defp handle_result(:main_menu, client_id), do: main_menu(client_id)
  defp handle_result(_, client_id), do: main_menu(client_id)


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
