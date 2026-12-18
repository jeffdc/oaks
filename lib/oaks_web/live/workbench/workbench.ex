defmodule OaksWeb.Workbench do
  @moduledoc """
  The workbench's web helpers: its paths, the selection in a species
  page's URL, and the external references for a species. The sources
  page selects a source with `?src=<id>` and opens the new source form
  with `?new=1`.

  A species page's selection lives in its URL (`?c=<character key>`,
  `?p=<part key>`, `?e=<entry>`), so reload and back work and the palette
  can link anywhere. `?m=<key>` on a species' material entry or a taxon's
  page finds one material by its key. The writing view is `?v=write` on a
  species page, with the selection kept so `w` returns to it, and the open
  section is `?s=<id>` on a species or taxon page.
  """

  use OaksWeb, :verified_routes

  alias Oaks.Links
  alias Oaks.Workbench

  @typedoc "An external reference: its name, URL and group."
  @type external_reference :: %{name: String.t(), url: String.t(), group: :main | :regional}

  # -- Paths and the selection --

  @doc """
  A species workspace's path, with the selection (if any) in its query,
  and in the writing view (`write: true`) with its open section
  (`section: id`); on the source text entry, the row it opens on
  (`source: id`).

      iex> OaksWeb.Workbench.species_path("nigra", {:character, "leaf.shape"}, write: true, section: 7)
      "/workbench/nigra?c=leaf.shape&s=7&v=write"
  """
  @spec species_path(String.t(), Workbench.selection(), keyword()) :: String.t()
  def species_path(name, selection, opts \\ []) do
    case selection_query(selection) ++ writing_query(opts) do
      [] -> ~p"/workbench/#{name}"
      query -> ~p"/workbench/#{name}?#{query}"
    end
  end

  @doc """
  The source text entry's path for a species, opened on a source's row,
  at one of its fields when given.

      iex> OaksWeb.Workbench.text_path("nigra", 2, :leaves)
      "/workbench/nigra?e=text&src=2#text-2-leaves"
  """
  @spec text_path(String.t(), integer(), atom() | nil) :: String.t()
  def text_path(name, source_id, field \\ nil) do
    anchor = if field, do: "text-#{source_id}-#{field}", else: "text-#{source_id}"
    species_path(name, {:entry, "text"}, source: source_id) <> "#" <> anchor
  end

  defp selection_query(nil), do: []
  defp selection_query({:character, key}), do: [c: key]
  defp selection_query({:part, key}), do: [p: key]
  defp selection_query({:entry, entry}), do: [e: entry]

  defp writing_query(opts) do
    if(opts[:write], do: [v: "write"], else: []) ++
      if(opts[:section], do: [s: opts[:section]], else: []) ++
      if opts[:source], do: [src: opts[:source]], else: []
  end

  @doc """
  A taxon workspace's path from its names below the genus (`[]`: the
  genus), with its open section (`section: id`).
  """
  @spec taxon_path([String.t()], keyword()) :: String.t()
  def taxon_path(path, opts \\ [])
  def taxon_path([], opts), do: with_query(~p"/workbench/taxa", writing_query(opts))
  def taxon_path(path, opts), do: with_query(~p"/workbench/taxa/#{path}", writing_query(opts))

  defp with_query(path, []), do: path
  defp with_query(path, query), do: path <> "?" <> URI.encode_query(query)

  @doc """
  Where an observation is: the observations of the species or taxon it is
  placed at (`Oaks.Workbench.ObservationItems`' subject ref), or the
  genus page's for nil (placed nowhere), with `open`, its iNat number, to
  open it there for classifying.
  """
  @spec observations_path(map() | nil, pos_integer()) :: String.t()
  def observations_path(ref, inat_id) do
    path =
      case ref do
        nil -> taxon_path([])
        %{level: "species", name: name} -> species_path(name, {:entry, "observations"})
        %{path: path} -> taxon_path(path)
      end

    %URI{query: query} = uri = URI.parse(path)
    params = URI.decode_query(query || "") |> Map.put("open", to_string(inat_id))
    URI.to_string(%{uri | query: URI.encode_query(params)})
  end

  @doc """
  The sources page's path: the list (`nil`), a source selected
  (`?src=<id>`), or the new source form (`:new`).

      iex> OaksWeb.Workbench.sources_path(12)
      "/workbench/sources?src=12"
  """
  @spec sources_path(integer() | :new | nil) :: String.t()
  def sources_path(selected \\ nil)
  def sources_path(nil), do: ~p"/workbench/sources"
  def sources_path(:new), do: ~p"/workbench/sources?#{[new: 1]}"
  def sources_path(id) when is_integer(id), do: ~p"/workbench/sources?#{[src: id]}"

  @doc """
  The workbench index with the add observation dialog open (`?add=`): on
  the observation with this iNat number, fetching it, or on its field
  (nil). Where the palette over a public page sends an add.

      iex> OaksWeb.Workbench.add_observation_path(1234)
      "/workbench?add=1234"
  """
  @spec add_observation_path(pos_integer() | nil) :: String.t()
  def add_observation_path(inat_id), do: ~p"/workbench?#{[add: inat_id || ""]}"

  @doc """
  The workbench index with one material open in its dialog
  (`?material=<id>`): where the palette over a public page sends a material
  that has no page of its own.

      iex> OaksWeb.Workbench.material_dialog_path(7)
      "/workbench?material=7"
  """
  @spec material_dialog_path(integer()) :: String.t()
  def material_dialog_path(id), do: ~p"/workbench?#{[material: id]}"

  @doc """
  Whether a species page's params ask for the writing view (`?v=write`).

      iex> OaksWeb.Workbench.writing?(%{"v" => "write"})
      true
  """
  @spec writing?(map()) :: boolean()
  def writing?(params), do: params["v"] == "write"

  @doc "The open section's id from a page's params (`?s=`), or nil."
  @spec section_id(map()) :: integer() | nil
  def section_id(params), do: OaksWeb.Params.int(params["s"])

  @doc """
  The path that finds one material where it lives (`home`, as
  `Oaks.Workbench.lookup/2` gives it): a species' material entry or a
  taxon's page, with the material's key as the keyword (`?m=`).
  """
  @spec material_path({:species, String.t()} | {:taxon, [String.t()]}, String.t()) :: String.t()
  def material_path({:species, name}, key), do: ~p"/workbench/#{name}?#{[e: "material", m: key]}"
  def material_path({:taxon, []}, key), do: ~p"/workbench/taxa?#{[m: key]}"
  def material_path({:taxon, path}, key), do: ~p"/workbench/taxa/#{path}?#{[m: key]}"

  @doc """
  Reads the selection from a species page's params: a character (`c`), a
  part (`p`) or one of `Oaks.Workbench.entries/0` (`e`), else nil.

      iex> OaksWeb.Workbench.selection(%{"c" => "leaf.shape"})
      {:character, "leaf.shape"}

      iex> OaksWeb.Workbench.selection(%{"e" => "nonsense"})
      nil
  """
  @spec selection(map()) :: Workbench.selection()
  def selection(%{"c" => key}) when is_binary(key) and key != "", do: {:character, key}
  def selection(%{"p" => key}) when is_binary(key) and key != "", do: {:part, key}

  def selection(%{"e" => entry}) when is_binary(entry) do
    if entry in Workbench.entries(), do: {:entry, entry}
  end

  def selection(_params), do: nil

  # -- External references --

  # Jeff, 2026-12-02, in his order. A pattern's {epithet} is the stored name,
  # its words percent-encoded and joined by the separator the site uses for a
  # space. :usda and :feis are the species' stored links; :oaks_of_the_world
  # is its Oaks of the World row's URL.
  @references [
    {"iNaturalist", :main, "https://www.inaturalist.org/taxa/Quercus-{epithet}", "-"},
    {"POWO", :main, "https://powo.science.kew.org/results?q=Quercus%20{epithet}", "%20"},
    {"GBIF", :main, "https://www.gbif.org/taxon/search?q=quercus+{epithet}", "+"},
    {"BHL", :main, "https://www.biodiversitylibrary.org/name/Quercus_{epithet}", "_"},
    {"Google Scholar", :main, "https://scholar.google.com/scholar?q=%22Quercus+{epithet}%22",
     "+"},
    {"BONAP county map", :main, "http://bonap.net/MapGallery/County/Quercus%20{epithet}.png",
     "%20"},
    {"Flora of North America", :main, "https://floranorthamerica.org/Quercus_{epithet}", "_"},
    {"Weakley FSUS", :main,
     "https://fsus.ncbg.unc.edu/main.php?pg=show-taxon.php&plantname=Quercus+{epithet}", "+"},
    {"USDA PLANTS", :main, :usda},
    {"FEIS", :main, :feis},
    {"SEINet", :main,
     "https://swbiodiversity.org/seinet/taxa/index.php?taxon=Quercus%20{epithet}", "%20"},
    {"SERNEC", :main, "https://sernecportal.org/portal/taxa/index.php?taxon=Quercus%20{epithet}",
     "%20"},
    {"iDigBio", :main, "https://idigbio.gbif.us/occurrence/search?q=quercus+{epithet}", "+"},
    {"Go Botany", :regional, "https://gobotany.nativeplanttrust.org/species/quercus/{epithet}/",
     "%20"},
    {"Jepson eFlora", :regional,
     "https://ucjeps.berkeley.edu/eflora/search_eflora.php?name=Quercus+{epithet}", "+"},
    {"Oaks of the World", :main, :oaks_of_the_world}
  ]

  @doc """
  The external references for a species, in Jeff's order: the URL
  patterns built from its stored name, its stored USDA PLANTS and FEIS
  links, and its Oaks of the World row's URL. A stored reference the
  species lacks is left out. Go Botany and Jepson are in the `:regional`
  group. `rows` are the species' source rows.

  The species page's header row and the palette's commands both read
  this.
  """
  @spec references(
          %{
            required(:scientific_name) => String.t(),
            required(:external_links) => [Links.t()] | nil,
            optional(atom()) => any()
          },
          [map()]
        ) :: [external_reference()]
  def references(species, rows) do
    for {name, group, pattern, separator} <- Enum.map(@references, &with_separator/1),
        url = url(pattern, separator, species, rows),
        do: %{name: name, url: url, group: group}
  end

  defp with_separator({name, group, pattern}), do: {name, group, pattern, nil}
  defp with_separator(reference), do: reference

  defp url(:usda, _separator, species, _rows),
    do: stored_link(species, &(host(&1) == "plants.usda.gov"))

  defp url(:feis, _separator, species, _rows),
    do: stored_link(species, &(host(&1) == "fs.usda.gov" and String.contains?(&1, "/feis/")))

  defp url(:oaks_of_the_world, _separator, _species, rows) do
    Enum.find_value(rows, fn row -> host(row.url) == "oaksoftheworld.fr" && row.url end)
  end

  defp url(pattern, separator, species, _rows) do
    epithet =
      species.scientific_name
      |> String.split()
      |> Enum.map_join(separator, &URI.encode(&1, fn c -> URI.char_unreserved?(c) end))

    String.replace(pattern, "{epithet}", epithet)
  end

  defp stored_link(species, match?) do
    Enum.find_value(species.external_links || [], fn link -> match?.(link.url) && link.url end)
  end

  defp host(nil), do: nil
  defp host(url), do: Links.host(url)
end
