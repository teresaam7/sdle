import Config

config :server,
  servers: [
    %{id: :server1, host: "localhost", port: 5001},
    %{id: :server2, host: "localhost", port: 5002},
    %{id: :server3, host: "localhost", port: 5003},
    %{id: :server4, host: "localhost", port: 5004},
    %{id: :server5, host: "localhost", port: 5005}
  ],
  replication_factor: 3
