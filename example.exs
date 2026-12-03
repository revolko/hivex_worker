HivexWorker.Handler.handle_request(
  "create_container",
  %{
    "id" => 1,
    "name" => "mockserver",
    "image_name" => "mockserver/mockserver",
    "container_port" => 1080,
    "host_port" => 1080,
    "proxy_port" => 8080
  }
)
