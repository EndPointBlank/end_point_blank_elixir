defmodule EndPointBlank.Writers.RequestWriter do
  @moduledoc "Sends inbound request metadata to the EndPointBlank API."

  alias EndPointBlank.{BaseUrl, Config, Masking, RequestStore, VersionFinder, Writers}

  def write(%Plug.Conn{} = conn) do
    config = Config.get()

    payload =
      %{
        app_name: config.app_name,
        env: config.environment,
        uuid: RequestStore.get_uuid(),
        headers: Writers.reportable_headers(conn.req_headers),
        path: conn.request_path,
        http_method: conn.method,
        endpoint_version: VersionFinder.find(conn),
        request: read_body(conn),
        sent_at: utc_now()
      }
      |> Map.merge(BaseUrl.resolve(conn, config.trust_proxy_headers))

    payload = Masking.apply(payload, :request, Config.masking_rules(), Config.mask_hook())
    payload = Writers.truncate_body(payload, :request)

    Writers.write(:requests, config.log_mode, [payload])
  end

  defp read_body(conn) do
    case conn.body_params do
      %Plug.Conn.Unfetched{} -> nil
      params when map_size(params) > 0 -> encode(params)
      _ -> nil
    end
  end

  # Runs inside the host application's own request, so a body that cannot be
  # encoded is left out of the record rather than raised on (sc-1796).
  defp encode(params) do
    case params |> describe_uploads() |> Jason.encode() do
      {:ok, json} -> json
      {:error, _reason} -> nil
    end
  end

  # A multipart upload arrives as a %Plug.Upload{}, which has no JSON encoder.
  # Its contents and temporary path are not reported.
  defp describe_uploads(%Plug.Upload{} = upload),
    do: %{"filename" => upload.filename, "content_type" => upload.content_type}

  defp describe_uploads(%_{} = struct), do: struct
  defp describe_uploads(%{} = map), do: Map.new(map, fn {k, v} -> {k, describe_uploads(v)} end)
  defp describe_uploads(list) when is_list(list), do: Enum.map(list, &describe_uploads/1)
  defp describe_uploads(other), do: other

  defp utc_now, do: DateTime.utc_now() |> DateTime.to_iso8601()
end
