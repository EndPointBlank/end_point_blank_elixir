defmodule EndPointBlank.Writers do
  @moduledoc "Dispatch helper — routes payloads to the direct or delayed writer."

  alias EndPointBlank.Writers.{DirectWriter, DelayedWriter}

  # Headers no request or response record ever carries, lower-cased and matched
  # in any letter case (sc-1470). A request record used to carry every inbound
  # header, so a caller's `authorization: Basic client_id:secret` or bearer
  # token, a proxy credential and its session cookie landed in the provider's
  # request log unless the provider had written a masking rule for them; a
  # response record likewise carried `set-cookie`. The writers drop these
  # before masking runs, rather than mask them, so no rule and no mask hook can
  # bring them back.
  #
  # sc-1626 added the other headers that commonly carry an API key or token.
  # Every SDK and intake's ingest backstop drop this same set; keep them in
  # step.
  @sensitive_headers ~w(
    authorization
    proxy-authorization
    cookie
    set-cookie
    x-api-key
    api-key
    x-auth-token
    x-access-token
    x-refresh-token
    x-amz-security-token
    x-csrf-token
    x-xsrf-token
    x-goog-api-key
    ocp-apim-subscription-key
  )

  # How much of a request or response body a record carries, in bytes.
  @max_body_bytes 1024

  def write(url_key, :direct, payloads), do: DirectWriter.write(url_key, payloads)
  def write(url_key, :delayed, payloads), do: DelayedWriter.write(url_key, payloads)

  @doc "The lower-cased names of the headers a record never carries (sc-1470, sc-1626)."
  def sensitive_headers, do: @sensitive_headers

  @doc """
  Turns a `Plug.Conn` header list into the map a record sends: every header but
  the ones in `sensitive_headers/0`, whatever their letter case.
  """
  def reportable_headers(headers) do
    headers
    |> Enum.reject(fn {name, _value} ->
      is_binary(name) and String.downcase(name) in @sensitive_headers
    end)
    |> Map.new()
  end

  @doc """
  Cuts the body under `key` to #{@max_body_bytes} bytes and marks the cut with
  `"..."`. Call it on a payload that is already masked: a cut JSON body no
  longer decodes, so a path rule would find nothing to mask in it (sc-1795).

  A multi-byte character at the cut is dropped, not split: half a character is
  not valid UTF-8, and encoding the record as JSON would raise.
  """
  def truncate_body(payload, key) do
    case payload do
      %{^key => body} when is_binary(body) and byte_size(body) > @max_body_bytes ->
        Map.put(payload, key, utf8_prefix(body, @max_body_bytes) <> "...")

      _ ->
        payload
    end
  end

  # A character is at most four bytes, so a cut leaves at most three stray
  # ones. A body that was not valid UTF-8 to begin with is cut at `size`.
  defp utf8_prefix(body, size) do
    prefix = binary_part(body, 0, size)

    Enum.find_value(0..3, prefix, fn drop ->
      candidate = binary_part(prefix, 0, size - drop)
      if String.valid?(candidate), do: candidate
    end)
  end
end
