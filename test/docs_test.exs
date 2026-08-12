defmodule Bonfire.RSS.DocsTest do
  use ExUnit.Case

  # bucket this into the backend CI leg: bare `ExUnit.Case` skips the tag the extension case templates apply, so without it this also runs in the federation job catch-all
  @moduletag :backend
  #   doctest Bonfire.RSS.PubSubHubbub, import: true
end
