# the extension is only part of some flavours' builds
if Code.ensure_loaded?(Bonfire.RSS) do
  defmodule Bonfire.RSS.SSRFTest do
    @moduledoc """
    Feeds, hubs and the topic pages checked for a hub link are fetched through the SSRF guard: a loopback or private host is never contacted unless its `host:port` is in the `ssrf_allow_hosts` allowlist.

    The site is a real HTTP server on this machine (`TestServer`), reached by dropping the `Req.Test` stub the test config puts in front of every request. A test that expects a refusal checks the server never received a request; the control with the host allowlisted checks the same call does arrive.
    """
    use ExUnit.Case, async: false

    @moduletag :backend

    alias Bonfire.Common.HTTP.TestServer
    alias Bonfire.RSS
    alias Bonfire.RSS.PubSubHubbub

    @feed """
    <?xml version="1.0"?>
    <rss version="2.0"><channel><title>Canary</title><link>http://canary.local/</link><description>d</description>
    <item><title>One</title><link>http://canary.local/1</link></item></channel></rss>
    """

    setup do
      previous = Application.get_env(:bonfire_rss, :req_options)
      Application.delete_env(:bonfire_rss, :req_options)

      on_exit(fn ->
        if previous,
          do: Application.put_env(:bonfire_rss, :req_options, previous),
          else: Application.delete_env(:bonfire_rss, :req_options)
      end)

      test_pid = self()

      port =
        TestServer.start(fn conn ->
          send(test_pid, {:hit, conn.method, conn.request_path})

          conn
          |> Plug.Conn.put_resp_content_type("application/rss+xml")
          |> Plug.Conn.resp(200, @feed)
        end)

      {:ok, base: "http://127.0.0.1:#{port}", host_port: "127.0.0.1:#{port}"}
    end

    defp allow!(host_port), do: Process.put(:ssrf_allow_hosts, [host_port])

    # a refused call may return an error or raise: both are a refusal, a request reaching the server is not
    defp attempt(fun) do
      fun.()
    rescue
      e -> {:error, e}
    catch
      kind, reason -> {:error, {kind, reason}}
    end

    describe "Bonfire.RSS.get/2" do
      test "control: an allowlisted host is fetched", %{base: base, host_port: host_port} do
        allow!(host_port)

        assert {:ok, %{rss: _}} = RSS.get(base <> "/feed.xml")
        assert_receive {:hit, "GET", "/feed.xml"}
      end

      test "a loopback host is refused without a request", %{base: base} do
        assert {:error, _} = attempt(fn -> RSS.get(base <> "/feed.xml") end)
        refute_receive {:hit, _, _}, 500
      end
    end

    describe "PubSubHubbub.discover/1" do
      test "control: an allowlisted host is fetched", %{base: base, host_port: host_port} do
        allow!(host_port)

        attempt(fn -> PubSubHubbub.discover(base <> "/feed.xml") end)
        assert_receive {:hit, "GET", "/feed.xml"}
      end

      test "a loopback host is refused without a request", %{base: base} do
        assert {:error, _} = attempt(fn -> PubSubHubbub.discover(base <> "/feed.xml") end)
        refute_receive {:hit, _, _}, 500
      end
    end

    describe "PubSubHubbub.subscribe/2" do
      test "control: an allowlisted hub receives the request", %{base: base, host_port: host_port} do
        allow!(host_port)

        attempt(fn ->
          PubSubHubbub.new(base <> "/hub", "https://callback.local/cb")
          |> PubSubHubbub.subscribe("https://topic.local/feed")
        end)

        assert_receive {:hit, "POST", "/hub"}
      end

      test "a loopback hub is refused without a request", %{base: base} do
        assert {:error, _} =
                 attempt(fn ->
                   PubSubHubbub.new(base <> "/hub", "https://callback.local/cb")
                   |> PubSubHubbub.subscribe("https://topic.local/feed")
                 end)

        refute_receive {:hit, _, _}, 500
      end
    end
  end
end
