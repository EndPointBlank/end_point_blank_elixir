defmodule EndPointBlank.Writers.ResponseWriter do
  @moduledoc "Sends response metadata to the EndPointBlank API."

  alias EndPointBlank.{Config, Masking, RequestStore, Writers}

  def write(%Plug.Conn{} = conn) do
    config = Config.get()

    payload = %{
      app_name: config.app_name,
      env: config.environment,
      uuid: RequestStore.get_uuid(),
      status: conn.status,
      headers: Writers.reportable_headers(conn.resp_headers),
      body: reportable_body(conn.resp_body),
      sent_at: utc_now(),
      route: conn.private[:epb_route] || conn.request_path,
      method: conn.method,
      data: %{},
      source_application_environment_id: RequestStore.get_source_env_id()
    }

    payload = Masking.apply(payload, :response, Config.masking_rules(), Config.mask_hook())
    payload = Writers.truncate_body(payload, :body)

    Writers.write(:responses, config.log_mode, [payload])
  end

  defp reportable_body(nil), do: nil

  # An image, a PDF or a gzipped body is not valid UTF-8, and encoding the
  # record as JSON would raise inside the host application's own response. Its
  # size is reported instead (sc-1796).
  defp reportable_body(body) do
    binary = IO.iodata_to_binary(body)

    if String.valid?(binary),
      do: binary,
      else: "[not text: #{byte_size(binary)} bytes]"
  end

  defp utc_now, do: DateTime.utc_now() |> DateTime.to_iso8601()
end
