import Config

config :cloud, :gossip,
  seed_nodes: [:server1, :server2, :server3],
  gossip_interval: 2_000,
  failure_timeout: 10_000
