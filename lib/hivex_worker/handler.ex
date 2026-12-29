defmodule HivexWorker.Handler do
  @moduledoc """
  The main interface for the worker.

  It is meant to be called by the Hivex main application -- will see what is possible.
  """

  alias HivexWorker.Handlers

  @doc """
  Handles requests from queen.

  Routes requests to the correct handler based on the `event` parameter.

  ## Parameters

   * `event`
   * `request`

  """
  def handle_request(event, request)
      when event in ["pull_image", "build_image", "import_image", "delete_image"] do
    GenServer.cast(Handlers.ImagesHandler, {event, request})
  end

  def handle_request(event, request)
      when event in ["create_container", "delete_container"] do
    GenServer.cast(Handlers.ContainersHandler, {event, request})
  end

  def handle_request(event, request) when event in ["create_volume", "delete_volume"] do
    GenServer.cast(Handlers.VolumesHandler, {event, request})
  end
end
