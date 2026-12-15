# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :oaks, :scopes,
  user: [
    default: true,
    module: Oaks.Accounts.Scope,
    assign_key: :current_scope,
    access_path: [:user, :id],
    schema_key: :user_id,
    schema_type: :id,
    schema_table: :users,
    test_data_fixture: Oaks.AccountsFixtures,
    test_setup_helper: :register_and_log_in_user
  ]

config :oaks,
  ecto_repos: [Oaks.Repo],
  generators: [timestamp_type: :utc_datetime]

# The public REST API is off the air while the Facts expansion lands (Jeff,
# 2026-11-27). Read on each request by OaksWeb.Plugs.PublicApi, never with
# compile_env, so a test can turn it off. Test config turns it on.
config :oaks, :public_api, false

# Configure the endpoint
config :oaks, OaksWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: OaksWeb.ErrorHTML, json: OaksWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Oaks.PubSub,
  live_view: [signing_salt: "S7Evz1w5"]

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  oaks: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
# The Nix dev shell and the Dockerfile set MIX_TAILWIND_PATH to a pinned, hashed
# binary; when it is unset the tailwind package downloads one to its default
# location under _build (see flake.nix, Dockerfile).
config :tailwind,
  version: "4.3.5",
  path: System.get_env("MIX_TAILWIND_PATH"),
  oaks: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{
      "NODE_PATH" => Enum.join([Path.expand("../deps", __DIR__), Mix.Project.build_path()], ":")
    }
  ]

# Species photo storage (Oaks.Storage.Images): the private oaks-images bucket,
# served by CloudFront on images.oakcompendium.org (infra/). The upload user's
# keys come from the environment (config/runtime.exs). dev.exs and test.exs
# swap the adapter.
config :oaks, :images,
  adapter: Oaks.Storage.S3,
  bucket: "oaks-images",
  cdn_url: "https://images.oakcompendium.org",
  distribution_id: "E1GM6FGGDJPT7E"

# Jeff's iNaturalist login: a load picks his comments, identification
# remarks and current ID out of each observation it fetches by it. His time
# zone: the dates his words were written on are his local ones. iNat's
# taxon id for Quercus: the backfill keeps only observations of oaks.
config :oaks, Oaks.Observations,
  inat_login: "jeffdc",
  time_zone: "America/New_York",
  inat_oak_taxon_id: 47_851

# Time zones from tz's bundled IANA data, never downloaded at runtime.
config :elixir, :time_zone_database, Tz.TimeZoneDatabase

# Durable background work in the app's SQLite database: species photo
# imports and storage cleanup (Oaks.Images), and loads of iNat observations
# (Oaks.Observations.LoadWorker). Both stop well within 10 minutes, so
# Lifeline only rescues runs a restart orphaned; the recovery sweep
# re-enqueues any unfinished photo work at boot and every 15 minutes.
config :oaks, Oban,
  engine: Oban.Engines.Lite,
  repo: Oaks.Repo,
  queues: [images: 2, observations: 1],
  pruner: [max_age: 7 * 24 * 60 * 60],
  lifeline: [rescue_after: {10, :minutes}],
  cron: [
    crontab: [
      {"@reboot", Oaks.Images.RecoveryWorker},
      {"*/15 * * * *", Oaks.Images.RecoveryWorker}
    ]
  ]

# ex_aws (Oaks.Storage.S3) on Req, the app's one HTTP client. Credentials are
# passed per request, never read from here.
config :ex_aws,
  http_client: ExAws.Request.Req,
  json_codec: Jason,
  region: "us-east-1"

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Redact secrets from logged request and socket connect params.
# "code" is a login TOTP or recovery code; "api_key" stays filtered in case an
# old client still sends the retired API key.
config :phoenix, :filter_parameters, ["password", "token", "api_key", "code"]

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
