defmodule Cloud.Replication.Quorum do
  @moduledoc """
  Implements replication with quorum (N=3, W=2, R=2).
  """

  require Logger

  @replication_factor 3
  @write_quorum 2
  @read_quorum 2
  @timeout 5_000

  @doc "Writes to N nodes, succeeds if W nodes acknowledge"
  def write(nodes, list_id, list, opts \\ []) do
    w = Keyword.get(opts, :write_quorum, @write_quorum)
    timeout = Keyword.get(opts, :timeout, @timeout)

    Logger.debug("Quorum write: list_id=#{list_id}, nodes=#{inspect(nodes)}, W=#{w}")

    tasks =
      Enum.map(nodes, fn node ->
        Task.async(fn ->
          try do
            case Cloud.Server.put(node, list_id, list) do
              {:ok, _, _} -> {node, :ok}
              {:error, _} -> {node, :error}
            end
          catch
            _, _ -> {node, :error}
          end
        end)
      end)

    results = Task.yield_many(tasks, timeout)
    Enum.each(tasks, &Task.shutdown(&1, :brutal_kill))

    {successful, failed} =
      Enum.reduce(results, {[], []}, fn
        {_task, {:ok, {node, :ok}}}, {succ, fail} -> {[node | succ], fail}
        {_task, {:ok, {node, :error}}}, {succ, fail} -> {succ, [node | fail]}
        {_task, nil}, {succ, fail} -> {succ, [:timeout | fail]}
        {_task, _}, {succ, fail} -> {succ, [:unknown | fail]}
      end)

    if length(successful) >= w do
      Logger.info("✓ Quorum write OK: #{length(successful)}/#{length(nodes)}")
      {:ok, successful, failed}
    else
      Logger.error("✗ Quorum write failed: #{length(successful)}/#{w}")
      {:error, {:quorum_not_reached, length(successful), w}}
    end
  end


  @doc "Reads from N nodes, succeeds if R nodes respond"
  def read(nodes, list_id, opts \\ []) do
    r = Keyword.get(opts, :read_quorum, @read_quorum)
    timeout = Keyword.get(opts, :timeout, @timeout)

    Logger.debug("Quorum read: list_id=#{list_id}, nodes=#{inspect(nodes)}, R=#{r}")

    tasks =
      Enum.map(nodes, fn node ->
        Task.async(fn ->
          try do
            case Cloud.Server.get(node, list_id) do
              {:ok, value} -> {:ok, value}
              {:error, _} -> :error
            end
          catch
            _, _ -> :error
          end
        end)
      end)

    results = Task.yield_many(tasks, timeout)
    Enum.each(tasks, &Task.shutdown(&1, :brutal_kill))

    values =
      results
      |> Enum.filter(fn {_task, res} -> match?({:ok, {:ok, _}}, res) end)
      |> Enum.map(fn {_task, {:ok, {:ok, value}}} -> value end)

    if length(values) >= r do
      Logger.info("✓ Quorum read OK: #{length(values)}/#{length(nodes)}")
      {:ok, resolve_conflicts(values)}
    else
      Logger.error("✗ Quorum read failed: #{length(values)}/#{r}")
      {:error, {:quorum_not_reached, length(values), r}}
    end
  end

  @doc "Returns current quorum configuration (N, W, R)"
  def config do
    %{
      replication_factor: @replication_factor,
      write_quorum: @write_quorum,
      read_quorum: @read_quorum,
      timeout: @timeout
    }
  end

  defp resolve_conflicts([]), do: nil
  defp resolve_conflicts([value]), do: value
  defp resolve_conflicts(values) do
    Enum.reduce(values, fn value, acc ->
      ShopListCore.List.merge(acc, value)
    end)
  end
end
