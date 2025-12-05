# lib/client/client_storage.ex
defmodule ShopListCore.Storage do
  @moduledoc """
  Operations for storage.
  Handles cache (ETS) + persistence (CubDB).
  """

  require Logger

  @doc """
  Fetches a list from cache or loads it from disk and caches it.
  """
  def get(cache, db, list_id) do
    case :ets.lookup(cache, list_id) do
      [{^list_id, list}] ->
        # Cache hit
        {:ok, list}

      [] ->
        # Cache miss - try disk
        case CubDB.get(db, list_id) do
          {:ok, list} ->
            # Cache for next reads
            :ets.insert(cache, {list_id, list})
            {:ok, list}

          :error ->
            {:error, :not_found}
          nil -> {:error, :not_found}
        end
    end
  end


  @doc """
  Write-through: Writes the list to cache and persists it to disk.
  """
  def put(cache, db, list_id, list) do
    :ets.insert(cache, {list_id, list})
    CubDB.put(db, list_id, list)
    :ok
  end


  @doc """
  Delete from both cache and disk.
  """
  def delete(cache, db, list_id) do
    :ets.delete(cache, list_id)
    CubDB.delete(db, list_id)
    :ok
  end


  @doc """
  List all list IDs stored from the disk.
  """
  def list_keys(db) do
    CubDB.select(db)
    |> Enum.map(fn {list_id, _list} -> list_id end)
  end


  @doc """
  Load all lists from disk into cache (on startup).
  """
  def load_all(cache, db) do
    count =
      CubDB.select(db)
      |> Enum.reduce(0, fn {list_id, list}, acc ->
        :ets.insert(cache, {list_id, list})
        acc + 1
      end)

    Logger.info("[Storage] Loaded #{count} lists from disk")
    count
  end


  @doc """
  Get cache statistics.
  """
  def cache_stats(cache) do
    %{
      size: :ets.info(cache, :size),
      memory: :ets.info(cache, :memory)
    }
  end
end
