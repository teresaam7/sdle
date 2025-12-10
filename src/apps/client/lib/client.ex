defmodule Client do
  def demo do
    Demo.TUI.start(node_name())
  end

  defp node_name do
    Node.self()
    |> to_string()
    |> String.split("@")
    |> hd()
  end
end
