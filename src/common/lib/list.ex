defmodule ShoppingList.List do
  @moduledoc """
   Struct and functions for manipulating shopping lists.
  """

  alias ShoppingList.Item

  defstruct [
    :id,
    :name,
    :items,        # map->%{item_id => item struct}
    :timestamp     # int-> vai ser relativo do proj
  ]


  #list = ShoppingList.List.new("listaFixe", 0)
  def new(name, timestamp) do
    %__MODULE__{
      id: UUID.uuid4(),
      name: name,
      items: %{},
      timestamp: timestamp
    }

  end
  # nao sei se seria util podermos criar logo uma lista ja com items idk ?


  #list = ShoppingList.List.add_item(list, "Apple", 1, 1)
  def add_item(list, item_name, timestamp, quantity \\ 1) do

    item = Item.new(item_name, timestamp, quantity)
    new_items = Map.put(list.items, item.id, item)

    %{list |
      items: new_items,
      timestamp: timestamp
    }

  end


  #list = ShoppingList.List.remove_item(list, 2, " * copiar o id do item*" )
  def remove_item(list, timestamp, item_id) do
    new_items = Map.delete(list.items, item_id)

    %{list |
      items: new_items,
      timestamp: timestamp
    }
  end


  #list = ShoppingList.List.update_item(list, " * copiar o id do item*", %{acquired: 1}, 3)
  def update_item(list, item_id, changes, timestamp) do
    new_items =
      if Map.has_key?(list.items, item_id) do
        Map.update!(list.items, item_id, &Item.update(&1, changes))
      else
        list.items
      end

    %{list | items: new_items, timestamp: timestamp}
  end


  #ShoppingList.List.get_items(list)
  def get_items(list) do

    Map.values(list.items)

  end


end
