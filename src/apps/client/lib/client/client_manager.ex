defmodule Client.Manager do

  alias ShopListCore.ItemCRDT
  alias ShopListCore.ListCRDT

  def create_list(opts \\ []) do
    list_id = UUID.uuid4()
    metadata = %{
      name: Keyword.get(opts, :name, "Shopping List")
    }

    primary = Cloud.HashRingManager.get_primary(list_id)
    Cloud.Server.create_list(primary, list_id, metadata)
  end
end
