defmodule HivexWorker.HiveConnection do
  @moduledoc """
  Connection to the Hive -- to the Hivex application.

  Upon joining the channel, the worker resends all replies from the dead letter.

  The dead letter is bound to this server. That means that it is initialized upon every (re)start
  of the server. Moreover, if this server is down, the dead letter does not exist, thus handlers
  cannot store replies to queen.
  """

  use Slipstream

  require Logger

  alias HivexWorker.Handler

  @topic_prefix "hive"
  @replies_dead_letter_max_length 1_000

  def start_link(args) do
    Slipstream.start_link(__MODULE__, args, name: __MODULE__)
  end

  def send_reply(event, status, id) do
    GenServer.cast(__MODULE__, {:reply_to_queen, event, status, id})
  end

  @impl Slipstream
  def init(config) do
    Logger.debug(message: "Connecting to the Hive")
    worker_id = Application.fetch_env!(:hivex_worker, :worker_id)

    socket =
      new_socket()
      |> assign(:topic, "#{@topic_prefix}:#{worker_id}")
      |> assign(:replies_dead_letter, [])
      |> assign(:replies_dead_letter_len, 0)

    connect(socket, config)
  end

  @impl Slipstream
  def handle_connect(socket) do
    Logger.debug(message: "Joining topic")

    {:ok, join(socket, socket.assigns.topic, %{})}
  end

  @impl Slipstream
  def handle_join(topic, response, socket) do
    Logger.debug(message: "Joined topic", topic: topic, response: response)

    replies_dead_letter = Enum.reverse(socket.assigns.replies_dead_letter)

    socket =
      socket
      |> assign(:replies_dead_letter, [])
      |> assign(:replies_dead_letter_len, 0)

    socket =
      replies_dead_letter
      |> Enum.reduce(socket, fn {event, params}, socket ->
        Logger.debug(message: "Resending failed reply")
        push_message(socket, event, params)
      end)

    {:ok, socket}
  end

  @impl Slipstream
  def handle_message(_topic, event, message, socket) do
    Logger.debug(
      message: "Got message from the Queen",
      event: event,
      message: message,
      socket: socket
    )

    with :ok <- Handler.handle_request(event, message) do
      {:ok, socket}
    else
      {:error, reason} ->
        Logger.error(
          message: "Failed to handle request",
          reason: reason
        )

        {:stop, reason, socket}
    end
  end

  @impl Slipstream
  def handle_cast({:reply_to_queen, event, status, id}, socket) do
    socket = push_message(socket, event, %{"status" => status, "id" => id})

    {:noreply, socket}
  end

  @impl Slipstream
  def handle_disconnect(:closed_by_remote = reason, socket) do
    # Shutdown the connection client upon disconnect from the server
    # Currently, the supervisor tries to restart the connection. After 3 failed attempts
    # the whole worker is shutdown -- this is good, because without queen the worker is useless
    # TODO: gracefull shutdown -- maybe?
    Logger.debug(
      message: "Connection to hive closed by the queen",
      reason: reason,
      socket: socket
    )

    {:stop, reason, socket}
  end

  @impl Slipstream
  def handle_disconnect(_reason, socket) do
    case reconnect(socket) do
      {:ok, socket} -> {:ok, socket}
      {:error, reason} -> {:stop, reason, socket}
    end
  end

  defp push_message(socket, event, params) do
    with {:ok, _ref} <- push(socket, socket.assigns.topic, event, params) do
      socket
    else
      {:error, reason} ->
        Logger.error(
          message: "Failed to send a message to a topic",
          topic: socket.assigns.topic,
          reason: reason
        )

        enqueue_dead_letter(socket, {event, params})
    end
  end

  defp enqueue_dead_letter(socket, message) do
    if socket.assigns.replies_dead_letter_len >= @replies_dead_letter_max_length do
      Logger.warning(message: "Replies dead letter is full. Dropping the oldest reply.")

      socket
      |> assign(:replies_dead_letter, [
        message | Enum.drop(socket.assigns.replies_dead_letter, -1)
      ])
    else
      socket
      |> assign(:replies_dead_letter, [message | socket.assigns.replies_dead_letter])
      |> assign(:replies_dead_letter_len, socket.assigns.replies_dead_letter_len + 1)
    end
  end
end
