import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/cooking_scheduler start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :cooking_scheduler, CookingSchedulerWeb.Endpoint, server: true
end

config :cooking_scheduler, CookingSchedulerWeb.Endpoint,
  http: [port: String.to_integer(System.get_env("PORT", "4000"))]

# One shared password for the whole site (ADR 0015). Optional in development, required in
# production, ignored in tests (they set it themselves).
site_password = if config_env() != :test, do: System.get_env("SITE_PASSWORD")

if site_password do
  config :cooking_scheduler, site_password: site_password
end

if config_env() == :dev do
  # Reload browser tabs when matching files change.
  config :cooking_scheduler, CookingSchedulerWeb.Endpoint,
    live_reload: [
      web_console_logger: true,
      patterns: [
        # Static assets, except user uploads
        ~r"priv/static/(?!uploads/).*\.(js|css|png|jpeg|jpg|gif|svg)$",
        # Gettext translations
        ~r"priv/gettext/.*\.po$",
        # Router, Controllers, LiveViews and LiveComponents
        ~r"lib/cooking_scheduler_web/router\.ex$",
        ~r"lib/cooking_scheduler_web/(controllers|live|components)/.*\.(ex|heex)$"
      ]
    ]
end

if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: ecto://USER:PASS@HOST/DATABASE
      """

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  config :cooking_scheduler, CookingScheduler.Repo,
    # ssl: true,
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
    # For machines with several cores, consider starting multiple pools of `pool_size`
    # pool_count: 4,
    socket_options: maybe_ipv6

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host = System.get_env("PHX_HOST") || "example.com"

  System.get_env("SITE_PASSWORD") ||
    raise """
    environment variable SITE_PASSWORD is missing.
    Everything on the site is behind this one password; pick a long one.
    """

  # The cook screen works in the kitchen's local time, which comes from the OS clock's zone.
  # Without this a container runs in UTC and the clock is wrong for half the year.
  System.get_env("TZ") ||
    raise """
    environment variable TZ is missing.
    Set it to the kitchen's time zone, for example: Europe/London
    """

  config :cooking_scheduler, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :cooking_scheduler, CookingSchedulerWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://bandit.hexdocs.pm/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0}
    ],
    secret_key_base: secret_key_base

  # Photos go to a Tigris bucket, created with `fly storage create`, which sets these
  # secrets (the bucket as BUCKET_NAME), or to the folder PHOTO_DIR, which the Docker image
  # sets. With neither, uploads are off.
  bucket = System.get_env("BUCKET_NAME")
  photo_dir = System.get_env("PHOTO_DIR")

  cond do
    bucket ->
      config :cooking_scheduler, CookingScheduler.Storage,
        adapter: CookingScheduler.Storage.Tigris

      config :cooking_scheduler, CookingScheduler.Storage.Tigris,
        bucket: bucket,
        host: System.get_env("TIGRIS_HOST") || "fly.storage.tigris.dev",
        access_key_id: System.fetch_env!("AWS_ACCESS_KEY_ID"),
        secret_access_key: System.fetch_env!("AWS_SECRET_ACCESS_KEY")

    photo_dir ->
      config :cooking_scheduler, CookingScheduler.Storage, adapter: CookingScheduler.Storage.Local
      config :cooking_scheduler, CookingScheduler.Storage.Local, root: photo_dir

    true ->
      :ok
  end

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :cooking_scheduler, CookingSchedulerWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://plug.hexdocs.pm/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :cooking_scheduler, CookingSchedulerWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.

  # ## Configuring the mailer
  #
  # In production you need to configure the mailer to use a different adapter.
  # Here is an example configuration for Mailgun:
  #
  #     config :cooking_scheduler, CookingScheduler.Mailer,
  #       adapter: Swoosh.Adapters.Mailgun,
  #       api_key: System.get_env("MAILGUN_API_KEY"),
  #       domain: System.get_env("MAILGUN_DOMAIN")
  #
  # Most non-SMTP adapters require an API client. Swoosh supports Req, Hackney,
  # and Finch out-of-the-box. This configuration is typically done at
  # compile-time in your config/prod.exs:
  #
  #     config :swoosh, :api_client, Swoosh.ApiClient.Req
  #
  # See https://swoosh.hexdocs.pm/Swoosh.html#module-installation for details.
end
