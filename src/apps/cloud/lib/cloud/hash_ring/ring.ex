defmodule Cloud.HashRing do
  @moduledoc """
  Consistent Hash Ring implementation with virtual nodes.
  """

  @virtual_nodes 3

  def new(servers) do
    servers
    |> Enum.flat_map(&create_virtual_nodes/1)
    |> Enum.sort_by(fn {hash, _server} -> hash end)
  end

  defp create_virtual_nodes(server) do
    for i <- 1..@virtual_nodes do
      key = "#{server}_#{i}"
      hash = hash_sha256(key)
      {hash, server}
    end
  end

  def hash_sha256(key) when is_binary(key) do
    :crypto.hash(:sha256, key)
    |> Base.encode16(case: :lower)
  end

  def hash_sha256(key) do
    key |> to_string() |> hash_sha256()
  end

  def get_node(ring, list_id) do
    list_hash = hash_sha256(list_id)

    # find the first node with hash >= list_hash
    case Enum.find(ring, fn {hash, _server} -> hash >= list_hash end) do
      {_hash, server} ->
        server
      nil ->
        # wrap around to the first node
        {_hash, server} = List.first(ring)
        server
    end
  end

  def get_preference_list(ring, list_id, n) do
    list_hash = hash_sha256(list_id)

    # initial position in the ring
    start_pos = Enum.find_index(ring, fn {hash, _} -> hash >= list_hash end) || 0

    ring
    |> Stream.cycle()
    |> Stream.drop(start_pos)
    |> Stream.map(fn {_hash, server} -> server end)
    |> Stream.uniq()
    |> Enum.take(n)
  end

  def add_server(ring, new_server) do
    new_nodes = create_virtual_nodes(new_server)
    new_ring = (ring ++ new_nodes) |> Enum.sort_by(fn {hash, _} -> hash end)

    affected = identify_affected_servers(ring, new_nodes)

    {new_ring, affected}
  end


  def remove_server(ring, server_to_remove) do
    new_ring = Enum.reject(ring, fn {_hash, server} -> server == server_to_remove end)

    # find N successor servers for data transfer
    successors = get_successor_servers(ring, server_to_remove, 3)

    {new_ring, server_to_remove, successors}
  end

  def get_servers(ring) do
    ring
    |> Enum.map(fn {_, s} -> s end)
    |> Enum.uniq()
  end

  def stats(ring) do
    servers = get_servers(ring)

    distribution = Enum.reduce(ring, %{}, fn {_hash, server}, acc ->
      Map.update(acc, server, 1, &(&1 + 1))
    end)

    %{
      total_nodes: length(ring),
      physical_servers: length(servers),
      servers: servers,
      virtual_nodes_per_server: div(length(ring), length(servers)),
      distribution: distribution
    }
  end

  defp identify_affected_servers(old_ring, new_nodes) do
    Enum.map(new_nodes, fn {hash, _new_server} ->
      get_predecessor_server(old_ring, hash)
    end)
    |> Enum.uniq()
  end

  defp get_predecessor_server(ring, hash) do
    case Enum.reverse(ring) |> Enum.find(fn {h, _} -> h < hash end) do
      {_h, server} -> server
      nil ->
        {_h, server} = List.last(ring)
        server
    end
  end

  defp get_successor_servers(ring, removed_server, n) do
    case Enum.find(ring, fn {_h, s} -> s == removed_server end) do
      {first_hash, _} ->
        pos = Enum.find_index(ring, fn {h, _} -> h == first_hash end)

        ring
        |> Stream.cycle()
        |> Stream.drop(pos + 1)
        |> Stream.map(fn {_h, s} -> s end)
        |> Stream.uniq()
        |> Stream.reject(&(&1 == removed_server))
        |> Enum.take(n)

      nil ->
        []
    end
  end
end
