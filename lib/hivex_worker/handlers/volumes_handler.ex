defmodule HivexWorker.Handlers.VolumesHandler do
  @moduledoc """
  GenServer handling volumes.
  """

  require Logger

  use GenServer

  alias DockerEx.Volumes
  alias HivexWorker.HiveConnection

  def start_link(args) do
    GenServer.start_link(__MODULE__, args, name: __MODULE__)
  end

  @impl true
  def init(initial_state) do
    {:ok, initial_state}
  end

  @impl true
  def handle_cast({"create_volume" = event, %{"id" => id, "name" => name}}, state) do
    Logger.info(
      message: "Creating volume",
      name: name,
      id: id
    )

    case %Volumes.CreateVolume{Name: name} |> Volumes.create_volume() do
      {:ok, volume} ->
        Logger.info(
          message: "Volume created",
          volume: volume
        )

        HiveConnection.send_reply(event, :ok, id)

      {:error, reason} ->
        Logger.error(
          message: "Failed to create volume",
          reason: reason
        )

        HiveConnection.send_reply(event, :error, id)
    end

    {:noreply, state}
  end

  @impl true
  def handle_cast({"delete_volume" = event, %{"id" => id, "name" => name}}, state) do
    Logger.info(
      message: "Deleting volume",
      name: name,
      id: id
    )

    case Volumes.delete_volume(name) do
      {:ok, _} ->
        Logger.info(
          message: "Volume deleted",
          name: name
        )

        HiveConnection.send_reply(event, :ok, id)

      {:error, reason} ->
        Logger.error(
          message: "Failed to delete volume",
          reason: reason
        )

        HiveConnection.send_reply(event, :error, id)
    end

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
end
