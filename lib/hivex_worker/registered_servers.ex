defmodule HivexWorker.RegisteredServers do
  @moduledoc """
  Agent storing info about registered servers.
  """

  use Agent

  defstruct [:proxy_socket_pid]

  def start_link(_) do
    Agent.start_link(fn -> %{} end, name: __MODULE__)
  end

  def register_proxy_connection(name, proxy_socket_pid) do
    Agent.update(__MODULE__, fn servers ->
      Map.put(servers, name, %__MODULE__{proxy_socket_pid: proxy_socket_pid})
    end)
  end

  def deregister_server(name) do
    Agent.get_and_update(__MODULE__, fn servers ->
      {dereg_server, servers} = Map.pop(servers, name)
      {dereg_server && dereg_server.proxy_socket_pid, servers}
    end)
  end
end
