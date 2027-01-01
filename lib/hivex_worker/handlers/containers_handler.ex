defmodule HivexWorker.Handlers.ContainersHandler do
  @moduledoc """
  GenServer handling containers.

  Uses HivexWorker.RegisteredServers for storing info about registered servers. For now it stores
  PID of the proxy socket. The PID is used to enable killing of the proxy connection.
  """

  require Logger

  use GenServer

  alias DockerEx.Containers
  alias HivexWorker.HiveConnection
  alias HivexWorker.RegisteredServers

  def start_link(args) do
    GenServer.start_link(__MODULE__, args, name: __MODULE__)
  end

  @impl true
  def init(initial_state) do
    {:ok, initial_state}
  end

  @impl true
  def handle_cast(
        {"create_container" = event,
         %{
           "id" => id,
           "name" => name,
           "image_name" => image_name,
           "container_port" => container_port,
           "host_port" => host_port,
           "private" => true,
           "mounts" => mounts
         }},
        state
      ) do
    Logger.info(
      message: "Creating private container",
      name: name,
      image: image_name,
      container_port: container_port
    )

    with {:ok, _container_id} <-
           initialize_container(name, image_name, container_port, host_port, [], mounts) do
      Logger.info(
        message: "Container started",
        name: name
      )

      HiveConnection.send_reply(event, :ok, id)
    else
      {:error, reason} ->
        Logger.error(message: "Failed to initialize container", reason: reason)
        HiveConnection.send_reply(event, :error, id)
    end

    {:noreply, state}
  end

  @impl true
  def handle_cast(
        {"create_container" = event,
         %{
           "id" => id,
           "name" => name,
           "image_name" => image_name,
           "container_port" => container_port,
           "host_port" => host_port,
           "proxy_port" => proxy_port,
           "private" => false,
           "mounts" => mounts
         }},
        state
      ) do
    Logger.info(
      message: "Creating container",
      name: name,
      image: image_name,
      container_port: container_port,
      proxy_port: proxy_port
    )

    server = %HivexProxyClient.Server{
      ip: :localhost,
      port: to_port(host_port),
      proxy_listener_port: to_port(proxy_port)
    }

    with {:ok, _container_id} <-
           initialize_container(name, image_name, container_port, host_port, [], mounts),
         {:ok, pid} <- HivexProxyClient.ConnectionsSupervisor.register_server(server) do
      Logger.info(
        message: "Container started and registered",
        name: name
      )

      RegisteredServers.register_proxy_connection(name, pid)
      HiveConnection.send_reply(event, :ok, id)
    else
      {:error, reason} ->
        Logger.error(message: "Failed to initialize or register container", reason: reason)
        HiveConnection.send_reply(event, :error, id)
    end

    {:noreply, state}
  end

  # delete is destructive best effort; queen does not care about the result
  @impl true
  def handle_cast({"delete_container" = event, %{"id" => id, "name" => name}}, state) do
    case Containers.delete_container(name, force: true) do
      {:ok, _} -> Logger.debug(message: "Container deleted", name: name)
      _ -> Logger.warning(message: "Failed to delete container", name: name)
    end

    tunnel_client_pid = RegisteredServers.deregister_server(name)

    case deregister_server(tunnel_client_pid) do
      :ok -> Logger.debug(message: "Server deregistered", name: name)
      _ -> Logger.warning(message: "Failed to deregister server", name: name)
    end

    Logger.info(message: "Container deleted", name: name)
    HiveConnection.send_reply(event, :ok, id)
    {:noreply, state}
  end

  @impl true
  def handle_cast(request, state) do
    Logger.error(
      message: "Unrecognized request",
      request: request
    )

    {:noreply, state}
  end

  defp deregister_server(nil), do: :ok

  defp deregister_server(pid) do
    HivexProxyClient.ConnectionsSupervisor.deregister_server(pid)
  catch
    :exit, {:noproc, _} ->
      Logger.warning(message: "Proxy connection process already killed", pid: pid)
      {:error, :noproc}
  end

  defp create_container(name, image_name, container_port, host_port, env, mounts) do
    host_ip = "127.0.0.1"

    create_body = %Containers.CreateContainer{
      Image: image_name,
      HostConfig: %{
        "PortBindings" => %{
          "#{container_port}" => [
            %{"HostIp" => host_ip, "HostPort" => "#{host_port}"}
          ]
        },
        "Mounts" => mounts
      },
      Env: env
    }

    Containers.create_container(create_body, name: name)
  end

  # TODO: enforce the correct port format on queen side
  defp to_port(port) when is_integer(port), do: port
  defp to_port(port) when is_binary(port), do: String.to_integer(port)

  defp initialize_container(name, image_name, container_port, host_port, env, mounts) do
    with {:ok, %{"Id" => container_id}} <-
           create_container(name, image_name, container_port, host_port, env, mounts),
         {:ok, _} <- Containers.start_container(container_id) do
      Logger.debug(message: "Container started", name: name)
      {:ok, container_id}
    end
  end
end
