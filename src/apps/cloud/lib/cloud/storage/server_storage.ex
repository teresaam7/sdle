# lib/cloud/storage.ex
defmodule Cloud.ServerStorage do
  @moduledoc """
  Operations for server storage (ETS + CubDB).
  """

  require Logger

  @doc "Fetches a value from cache or loads it from disk and caches it"
  def get(ets_table, db, list_id) do
    case :ets.lookup(ets_table, list_id) do
      [{^list_id, list}] ->
        {:ok, list}

      [] ->
        case CubDB.get(db, list_id) do
          nil ->
            {:error, :not_found}

          list when is_map(list) ->
            # Cache for next reads
            :ets.insert(ets_table, {list_id, list})
            {:ok, list}
        end
    end
  end

  @doc "Writes a value to cache and persists it to disk"
  def put(ets_table, db, list_id, shopping_list) do
    :ets.insert(ets_table, {list_id, shopping_list})
    CubDB.put(db, list_id, shopping_list)
    :ok
  end

  @doc "Removes a value from both cache and disk"
  def delete(ets_table, db, list_id) do
    :ets.delete(ets_table, list_id)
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
end
