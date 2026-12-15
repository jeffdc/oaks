defmodule Oaks.INaturalist.ClientTest do
  @moduledoc "The pace and the retries every iNaturalist API request shares."
  use ExUnit.Case, async: true

  import Oaks.INaturalistFixtures

  alias Oaks.INaturalist
  alias Oaks.INaturalist.{Client, Pacer}

  @moduletag :capture_log

  doctest Client
  doctest Pacer

  describe "get_json/2" do
    test "sends the app's user agent and the params given, nothing else" do
      Req.Test.stub(INaturalist, fn conn ->
        assert Plug.Conn.get_req_header(conn, "user-agent") == [
                 "OakCompendium/1.0 (oakcompendium.org)"
               ]

        assert conn.query_string == "taxon_id=47851"
        assert Plug.Conn.get_req_header(conn, "authorization") == []
        Req.Test.json(conn, %{"results" => []})
      end)

      assert Client.get_json("observations", taxon_id: 47_851) == {:ok, %{"results" => []}}
    end

    test "tries again when iNat is busy or failing, then gets through" do
      for status <- [429, 500, 502, 503, 504] do
        {:ok, tries} = Agent.start_link(fn -> 0 end)

        stub_api(fn _path, _params ->
          if Agent.get_and_update(tries, &{&1, &1 + 1}) < 2, do: status, else: %{"ok" => true}
        end)

        assert Client.get_json("observations") == {:ok, %{"ok" => true}}, "#{status}"
        assert length(inat_requests()) == 3
      end
    end

    test "honours a retry-after header" do
      {:ok, tries} = Agent.start_link(fn -> 0 end)

      stub_api(fn _path, _params ->
        if Agent.get_and_update(tries, &{&1, &1 + 1}) == 0,
          do: {429, [{"retry-after", "30"}]},
          else: %{"ok" => true}
      end)

      assert Client.get_json("observations") == {:ok, %{"ok" => true}}
    end

    test "gives up after four retries" do
      stub_api(fn _path, _params -> 503 end)

      assert Client.get_json("observations") == {:error, {:http_error, 503}}
      assert length(inat_requests()) == 5
    end

    test "tries again when iNat can't be reached" do
      {:ok, tries} = Agent.start_link(fn -> 0 end)

      Req.Test.stub(INaturalist, fn conn ->
        Agent.update(tries, &(&1 + 1))
        Req.Test.transport_error(conn, :timeout)
      end)

      assert {:error, %Req.TransportError{reason: :timeout}} = Client.get_json("observations")
      assert Agent.get(tries, & &1) == 5
    end

    test "doesn't try again what won't change" do
      for {status, error} <- [
            {404, :not_found},
            {400, {:http_error, 400}},
            {403, {:http_error, 403}}
          ] do
        stub_api(fn _path, _params -> status end)
        assert Client.get_json("observations") == {:error, error}
        assert length(inat_requests()) == 1, "#{status}"
      end
    end

    test "refuses a 200 that isn't a JSON object" do
      Req.Test.stub(INaturalist, &Req.Test.text(&1, "<html>"))
      assert Client.get_json("observations") == {:error, :invalid_response}
    end
  end

  describe "the pacer" do
    setup do
      %{pacer: start_supervised!({Pacer, name: nil})}
    end

    test "spaces each request a full interval after the one before", %{pacer: pacer} do
      assert Pacer.reserve(1_000, pacer) == 0

      waits = for _ <- 1..3, do: Pacer.reserve(1_000, pacer)

      # Each reservation is made a moment after the one before.
      assert Enum.zip_with([1_000, 2_000, 3_000], waits, &(&1 - &2)) |> Enum.all?(&(&1 in 0..100))
    end

    test "doesn't wait when the interval is 0", %{pacer: pacer} do
      assert for(_ <- 1..5, do: Pacer.reserve(0, pacer)) == [0, 0, 0, 0, 0]
    end
  end
end
