defmodule ShopListCore.Storage do
  @moduledoc """
  Operations for storage.
  Handles cache (ETS) + persistence (CubDB).
  """

  require Logger

  @doc "Fetches a value from cache or loads it from disk and caches it"
  def get(cache, db, list_id) do
    case :ets.lookup(cache, list_id) do
      [{^list_id, list}] ->
        {:ok, list}

      [] ->
        case CubDB.get(db, list_id) do
          nil ->
            {:error, :not_found}

          list when is_map(list) ->
            # Cache for next reads
            :ets.insert(cache, {list_id, list})
            {:ok, list}
        end
    end
  end


  @doc "Writes a value to cache and persists it to disk"
  def put(cache, db, list_id, list) do
    :ets.insert(cache, {list_id, list})
    CubDB.put(db, list_id, list)
    :ok
  end


  @doc "Removes a value from both cache and disk"
  def delete(cache, db, list_id) do
    :ets.delete(cache, list_id)
    CubDB.delete(db, list_id)
    :ok
  end


  @doc "Returns all stored keys from the database"
  def list_keys(db) do
    CubDB.select(db)
    |> Enum.map(fn {key, _value} -> key end)
  end

  @doc "Returns the count of all stored lists"
  def count_lists(db) do
    CubDB.select(db)
    |> Enum.count()
  end


  @doc "Load all lists from disk into cache"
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


  @doc "Returns all list IDs with their names"
  def list_ids_with_names(db) do
    CubDB.select(db)
    |> Enum.map(fn {list_id, list} ->
      name = ShopListCore.LWWRegister.get(list.name_lww)
      {list_id, name}
    end)
  end


  @doc "Get cache statistics."
  def cache_stats(cache) do
    %{
      size: :ets.info(cache, :size),
      memory: :ets.info(cache, :memory)
    }
  end
end
