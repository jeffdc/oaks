defmodule OaksWeb.LogFormatterTest do
  @moduledoc """
  Production's log lines never carry a visitor's IP address, user agent or
  request path (rule W6). Bandit logs a 5xx crash with the `conn` in its
  metadata; these format such an event as production does.
  """
  use ExUnit.Case, async: true

  import Plug.Test, only: [conn: 2]
  import Plug.Conn, only: [put_req_header: 3]

  alias LoggerJSON.Formatters.Basic

  @ip "203.0.113.7"
  @user_agent "Mozilla/5.0 (Macintosh) TestBrowser/1.0"
  @token "SECRETSETUPTOKEN123"

  # A crash on a setup link, shaped as Bandit logs it (Bandit.Logger's
  # metadata: the conn and the plug, at :error).
  defp crash_event do
    conn =
      conn(:get, "/users/setup/#{@token}")
      |> put_req_header("x-forwarded-for", @ip)
      |> put_req_header("user-agent", @user_agent)

    %{
      level: :error,
      msg: {:string, "** (RuntimeError) boom"},
      meta: %{
        time: :logger.timestamp(),
        request_id: "F1234",
        conn: conn,
        plug: {OaksWeb.Endpoint, []},
        domain: [:elixir, :bandit]
      }
    }
  end

  defp format(formatter, event) do
    {module, config} = formatter
    event |> module.format(config) |> IO.iodata_to_binary()
  end

  test "a crash line keeps its message and request ID but no client details or path" do
    line = format(OaksWeb.LogFormatter.new(metadata: :all), crash_event())
    decoded = Jason.decode!(line)

    assert decoded["message"] =~ "boom"
    assert decoded["metadata"]["request_id"] == "F1234"
    refute Map.has_key?(decoded, "request")
    refute line =~ @ip
    refute line =~ @user_agent
    refute line =~ @token
  end

  test "LoggerJSON's Basic formatter alone would log them, which is why the wrapper exists" do
    line = format(Basic.new(metadata: :all), crash_event())

    assert line =~ @ip
    assert line =~ @token
  end
end
