defmodule ShopListCore.EWFlag do
  @moduledoc """
  Enable-Wins Flag CRDT.

  A boolean flag where enable operations win over disable operations
  in case of concurrent conflicts.Uses causal tracking with dots
  to ensure convergence.
  """

  defstruct [
    :enabled,    # boolean - current state
    :dots        # MapSet of {client_id, timestamp} tuples
  ]


  def new do
    %__MODULE__{
      enabled: false,
      dots: MapSet.new()
    }
  end

  def new(enabled, client_id, timestamp) when is_boolean(enabled) do
    dots = if enabled do
      MapSet.new([{client_id, timestamp}])
    else
      MapSet.new()
    end

    %__MODULE__{
      enabled: enabled,
      dots: dots
    }
  end


  def enable(flag, client_id, timestamp) do
    %{flag |
      enabled: true,
      dots: MapSet.new([{client_id, timestamp}])
    }
  end


  def disable(flag, _client_id, _timestamp) do # os _client.. nao sao usados pela funçao é só para manter a assinatura consistente com o enable
    %{flag |
      enabled: false,
      dots: MapSet.new()
    }
  end


  def merge(flag1, flag2) do
    cond do
      flag1.enabled and flag2.enabled ->
        %__MODULE__{
          enabled: true,
          dots: MapSet.union(flag1.dots, flag2.dots)
        }

      # Enable wins over disable
      flag1.enabled and not flag2.enabled ->
        flag1

      not flag1.enabled and flag2.enabled ->
        flag2

      # Both disabled
      true ->
        %__MODULE__{
          enabled: false,
          dots: MapSet.new()
        }
    end
  end

  def value(flag) do
    flag.enabled
  end

end
