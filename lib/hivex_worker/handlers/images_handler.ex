defmodule HivexWorker.Handlers.ImagesHandler do
  @moduledoc """
  GenServer handling images
  """

  require Logger

  use GenServer

  alias HivexWorker.HiveConnection

  def start_link(args) do
    GenServer.start_link(__MODULE__, args, name: __MODULE__)
  end

  @impl true
  def init(default_state) do
    {:ok, default_state}
  end

  @impl true
  def handle_cast(
        {"build_image" = event,
         %{"id" => id, "name" => name, "remote_url" => remote_url, "tag" => tag} = image},
        state
      ) do
    Logger.info(
      message: "Building image",
      image: image
    )

    with {:ok, _image} <- DockerEx.Images.build_image(remote_url, name, tag: tag) do
      Logger.info(
        message: "Image built successfully",
        image: image
      )

      HiveConnection.send_reply(event, :ok, id)
    else
      {:error, reason} ->
        Logger.error(
          message: "Failed to build the image",
          reason: reason
        )

        HiveConnection.send_reply(event, :error, id)
    end

    {:noreply, state}
  end

  @impl true
  def handle_cast(
        {"pull_image" = event, %{"id" => id, "name" => name, "tag" => tag} = image},
        state
      ) do
    Logger.info(
      message: "Pulling image",
      image: image
    )

    with {:ok, _image} <- DockerEx.Images.create_image(name, tag: tag) do
      Logger.info(
        message: "Image pulled successfully",
        image: image
      )

      HiveConnection.send_reply(event, :ok, id)
    else
      {:error, reason} ->
        Logger.error(
          message: "Failed to pull the image",
          reason: reason
        )

        HiveConnection.send_reply(event, :error, id)
    end

    {:noreply, state}
  end

  @impl true
  def handle_cast(
        {"import_image" = event,
         %{"id" => id, "name" => name, "tag" => tag, "archived_image" => archived_image}},
        state
      ) do
    Logger.info(message: "Importing image", image_id: id)

    with {:ok, archived_image} <- Base.decode64(archived_image),
         {:ok, [%{"stream" => "Loaded image: " <> ^name <> ":" <> ^tag <> _}]} <-
           DockerEx.Images.import_image(archived_image) do
      Logger.info(message: "Image imported successfully", image_id: id)

      HiveConnection.send_reply(event, :ok, id)
    else
      {:ok, [%{"stream" => "Loaded image:" <> _ = response}]} ->
        Logger.error(message: "Failed to import the image: Name mismatch", reason: response)
        # TODO: delete image
        HiveConnection.send_reply(event, :error, id)

      {_status, reason} ->
        Logger.error(message: "Failed to import the image", reason: reason)
        HiveConnection.send_reply(event, :error, id)
    end

    {:noreply, state}
  end

  @impl true
  def handle_cast(
        {"delete_image" = event, %{"id" => id, "name" => name, "tag" => tag}},
        state
      ) do
    Logger.info(message: "Deleting image", image_id: id)

    with {:ok, _} <- "#{name}:#{tag}" |> DockerEx.Images.delete_image() do
      Logger.info(message: "Image deleted successfully", image_id: id)

      HiveConnection.send_reply(event, :ok, id)
    else
      {_status, reason} ->
        Logger.error(message: "Failed to delete the image", reason: reason)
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
