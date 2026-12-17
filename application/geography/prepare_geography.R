############################ Preparing the data of the article on geography ############################
#
# Goal: build the tables read by `application/geography/index.qmd`, so that the page renders in a few
#   seconds and contains only the final computations. Run by hand, from the root of the website, after
#   each new version of the French database.
#
# Inputs: the cleaned tables of the French database (`FR_cleaned_tables_path`, defined in
#   `paths_and_packages.R`). Coordinates come from two public sources: geo.api.gouv.fr (towns,
#   départements) and Eurostat through {giscoR} (borders).
#
# Outputs, in `phd_data/website_data/geography/`:
#   - institution_city.csv   institution of defence -> city (to check by eye after each new version);
#   - cities.rds             coordinates of the cities (WGS 84 and Lambert-93);
#   - theses.rds             one row per thesis, with its city and period;
#   - careers.rds            thesis x supervisor, with the city where the supervisor was awarded the PhD;
#   - juries.rds             thesis x jury member, with the inferred home city of the member;
#   - titles_places.rds      theses whose title names a French place, with the distance to the university;
#   - texts.parquet          titles and abstracts, input of `embed_texts.py`;
#   - outlines.rds           shapes of the overseas places, for the frames of the maps;
#   - titles_countries.rds   foreign countries named in the titles (from `countries.csv`, next to this script);
#   - authors_country.rds    country of the author (IdRef) and joint theses (cotutelles);
#   - example_neighbours.rds the example of the text, see the end of the script;
#   - neighbours_*.rds       cities of the nearest theses in the language space (section 6, which needs
#                            the output of `embed_texts.py`);
#   - city_space.rds         position of the cities in the language space, by period (section 7);
#   - france.rds             borders for the maps.
#
# Main choices
#   - The unit is the CITY, not the university. Universities split after 1968 and merged after 2009
#     (Grenoble has six names in the data): a city is the only unit that can be followed for 125 years.
#     "Paris" is the whole Paris region (Nanterre, Cergy, Saclay, Versailles, Créteil...).
#   - Multi-site institutions go to their main site for economics (Normandie Université: Caen;
#     Bourgogne Franche-Comté: Dijon; Université de Lyon: Lyon; Institut Agro: Montpellier). This
#     affects about 230 theses, and slightly underestimates Rouen, Le Havre, Besançon and Saint-Étienne.
#   - The database does not give the university of the jury members. It is inferred from the theses they
#     supervise (section 4). The reviewers (rapporteurs), who must be external, are the check.
#
# Known weaknesses: the theses defended before 1969 are underestimated, and juries are only well
#   recorded from about 2015 (documentation of the database).

source(here::here("paths_and_packages.R"))
pacman::p_load(httr2, sf, giscoR, arrow)

geography_path <- here(data_path, "website_data", "geography")
dir.create(geography_path, showWarnings = FALSE, recursive = TRUE)

#: 1) Helpers ---------------------------------------------------------------------------------------

to_ascii <- function(x) stri_trans_general(str_to_lower(x), "Latin-ASCII")

#' Great-circle distance in kilometres between two vectors of points (decimal degrees)
distance_km <- function(lat_1, lon_1, lat_2, lon_2) {
  r <- pi / 180
  h <- sin((lat_2 - lat_1) * r / 2)^2 + cos(lat_1 * r) * cos(lat_2 * r) * sin((lon_2 - lon_1) * r / 2)^2
  6371 * 2 * asin(pmin(1, sqrt(h)))
}

# All the French communes with their coordinates and population, in one request to the official API
communes <- request("https://geo.api.gouv.fr/communes") |>
  req_url_query(fields = "nom,centre,population") |>
  req_retry(max_tries = 5) |>
  req_perform() |>
  resp_body_json(simplifyVector = TRUE)
communes <- tibble(name = communes$nom, population = communes$population,
                   lon = map_dbl(communes$centre$coordinates, 1), lat = map_dbl(communes$centre$coordinates, 2)) |>
  filter(lat > 41, lon > -6) # metropolitan France only: the largest Saint-Denis is in Réunion

#' Coordinates of a French town: the most populated one with this name
get_town <- function(town) {
  found <- communes |> filter(name == town) |> slice_max(population, n = 1, with_ties = FALSE)
  if (nrow(found) == 0) cli_abort("Town not found: {.val {town}}.")
  found |> select(name, lon, lat)
}

# Seven periods, cut at the world wars, at the reform of 1968 (first theses of the new universities: 1969),
# at the reform of the doctorate (1984, theses.fr starts in 1985), then every fifteen years
period_breaks <- c(1898, 1914, 1944, 1968, 1984, 1999, 2014, 2026)
period_labels <- c("1899-1914", "1915-1944", "1945-1968", "1969-1984", "1985-1999", "2000-2014", "2015-2026")

#: 2) From institutions to cities -------------------------------------------------------------------

thesis_metadata <- readRDS(here(FR_cleaned_tables_path, "thesis_metadata.rds")) |>
  as_tibble() |>
  filter(preferred_record) # one record per thesis

# The order matters: the first pattern found in the IdRef name of the institution wins
city_rules <- tribble(
  ~city, ~pattern,
  "Abroad", "Mendelova|Illinois|Anvers|Dakar",
  "Algiers", "Alger",
  "Réunion", "Réunion",
  "Antilles-Guiana", "Antilles|Guyane",
  "Pacific", "Nouvelle-Calédonie|Polynésie|française du Pacifique",
  "Paris", paste0("Paris|Nanterre|Panthéon|Sorbonne|Dauphine|Versailles|Cergy|Évry|Marne-la-Vallée|",
                  "Gustave Eiffel|polytechnique \\(Palaiseau|Jouy-en-Josas|Rueil|ponts et chaussées|",
                  "AgroParisTech|HESAM|Pierre et Marie Curie|pratique des [Hh]autes|recherche scientifique|",
                  "techniques nucléaires|vétérinaire et forestier de France|génie rural"),
  "Aix-Marseille", "Aix-Marseille|Cézanne|Provence",
  "Grenoble", "Grenoble",
  "Lyon", "Lyon",
  "Saint-Étienne", "Saint-Étienne",
  "Montpellier", "Montpellier|Institut Agro",
  "Toulouse", "Toulouse",
  "Bordeaux", "Bordeaux",
  "Nice", "Nice|Côte d.Azur",
  "Dijon", "Dijon|Bourgogne",
  "Besançon", "Franche-Comté|Louis Pasteur \\(2025",
  "Strasbourg", "Strasbourg",
  "Mulhouse", "Haute-Alsace",
  "Nancy-Metz", "Nancy|Lorraine|Metz",
  "Lille", "Lille|hautes études commerciales du Nord",
  "Valenciennes", "Hauts-de-France",
  "Arras", "Artois",
  "Dunkerque", "Littoral",
  "Amiens", "Picardie",
  "Compiègne", "Compiègne",
  "Reims", "Reims",
  "Rennes", "Rennes|Agrocampus",
  "Brest", "Bretagne Occidentale|Brest",
  "Vannes", "Bretagne Sud",
  "Nantes", "Nantes|Mines-Télécom Atlantique",
  "Angers", "Angers",
  "Le Mans", "Le Mans",
  "Caen", "Caen|Normandie Université",
  "Rouen", "Rouen",
  "Le Havre", "Havre",
  "Tours", "Tours",
  "Orléans", "Orléans",
  "Poitiers", "Poitiers",
  "La Rochelle", "La Rochelle",
  "Limoges", "Limoges",
  "Clermont-Ferrand", "Clermont",
  "Pau", "Pau ",
  "Perpignan", "Perpignan",
  "Nîmes", "N[îi]mes",
  "Avignon", "Avignon",
  "Toulon", "Toulon",
  "Corte", "Corse",
  "Chambéry", "Savoie"
)

find_city <- function(institution) {
  city <- rep(NA_character_, length(institution))
  for (i in seq_len(nrow(city_rules))) {
    hit <- is.na(city) & str_detect(coalesce(institution, ""), city_rules$pattern[i])
    city[hit] <- city_rules$city[i]
  }
  city
}

theses <- thesis_metadata |>
  # The university when the institution of defence is one of its faculties, as advised in the documentation
  mutate(university = if_else(coalesce(university_name, "") == "", institution_thesis_name, university_name),
         city = find_city(university),
         period = cut(year_defence, period_breaks, period_labels)) |>
  select(thesis_id, year = year_defence, period, university, city, language)

theses |>
  count(city, university, sort = TRUE) |>
  arrange(city, desc(n)) |>
  write_csv(here(geography_path, "institution_city.csv"))
cli_alert_info("{sum(is.na(theses$city))} thes{?is/es} without city, {sum(is.na(theses$year))} without year.")

# The few theses without city or year, or in a foreign institution, are left out of all the analyses
theses <- theses |> filter(!is.na(city), city != "Abroad", !is.na(year))
saveRDS(theses, here(geography_path, "theses.rds"))

# Places out of metropolitan France, drawn in small frames on the maps
places_outside <- c("Algiers", "Réunion", "Antilles-Guiana", "Pacific")

cities <- tibble(city = setdiff(unique(theses$city), places_outside)) |>
  mutate(name = case_when(city == "Aix-Marseille" ~ "Marseille", city == "Nancy-Metz" ~ "Nancy", .default = city),
         town = map(name, get_town)) |>
  unnest(town, names_sep = "_") |>
  select(city, lon = town_lon, lat = town_lat)
cities <- cities |>
  st_as_sf(coords = c("lon", "lat"), crs = 4326, remove = FALSE) |>
  st_transform(2154) |>
  mutate(x = st_coordinates(geometry)[, 1], y = st_coordinates(geometry)[, 2]) |>
  st_drop_geometry()
saveRDS(cities, here(geography_path, "cities.rds"))

# Borders: metropolitan France and the historical regions (NUTS 2), in Lambert-93
france <- gisco_get_nuts(year = "2021", nuts_level = 2, country = "FR", resolution = "10", epsg = "4326") |>
  filter(!str_detect(NUTS_ID, "^FRY")) |>
  st_transform(2154) |>
  select(region = NAME_LATN)
saveRDS(france, here(geography_path, "france.rds"))

# Outlines for the frames: each territory in its own frame, without common scale
outline_of <- function(nuts = NULL, country = NULL, box = NULL) {
  shape <- if (!is.null(nuts)) {
    gisco_get_nuts(year = "2021", nuts_level = 2, country = "FR", resolution = "03", epsg = "4326") |> filter(NUTS_ID %in% nuts)
  } else {
    gisco_get_countries(country = country, resolution = "03", epsg = "4326")
  }
  shape <- st_geometry(shape)
  if (!is.null(box)) shape <- suppressWarnings(st_crop(st_make_valid(shape), box))
  st_union(shape)
}
sf_use_s2(FALSE) # planar cropping is enough for small outlines
outlines <- list(
  "Antilles-Guiana" = outline_of(nuts = c("FRY1", "FRY2")), # Guadeloupe and Martinique
  "Réunion" = outline_of(nuts = "FRY4"),
  "Pacific" = outline_of(country = "NC"), # New Caledonia; French Polynesia is too scattered to be drawn
  "Algiers" = outline_of(country = "DZ", box = c(xmin = 0.5, ymin = 34.7, xmax = 5.5, ymax = 38))
)
sf_use_s2(TRUE)
saveRDS(outlines, here(geography_path, "outlines.rds"))

#: 3) Careers: from the city of the PhD to the city of supervision -----------------------------------

edges <- readRDS(here(FR_cleaned_tables_path, "thesis_edge.rds")) |>
  as_tibble() |>
  # Persons without IdRef cannot be followed from one thesis to another
  filter(!str_detect(entity_id, "^temp")) |>
  inner_join(theses, by = "thesis_id")

supervisions <- edges |>
  filter(entity_role == "supervisor") |>
  distinct(thesis_id, entity_id, year, period, city, university)

own_phd <- edges |>
  filter(entity_role %in% c("author", "coauthor")) |>
  distinct(entity_id, phd_id = thesis_id, phd_year = year, phd_city = city)

careers <- supervisions |>
  inner_join(own_phd, by = "entity_id", relationship = "many-to-many") |>
  # Several theses are possible before 1984 (3e cycle, then État): keep the last one before the supervision
  filter(phd_year < year) |>
  slice_max(phd_year, by = c(thesis_id, entity_id), with_ties = FALSE)
saveRDS(list(supervisions = supervisions, careers = careers), here(geography_path, "careers.rds"))
cli_alert_success("PhD found for {nrow(careers)} supervisions out of {nrow(supervisions)}.")

#: 4) Juries: home city of the members ---------------------------------------------------------------

# A jury member belongs to the university where they supervise theses around the same date: the most
# frequent one within ten years, recent supervisions counting more (weight exp(-gap / 5)). The affiliations
# of IdRef are not used: some university libraries record them much more than others (Strasbourg has 214
# persons, Montpellier very few), which would draw a map of cataloguing practices.
jury <- edges |>
  filter(entity_role %in% c("president", "reviewer", "member")) |>
  distinct(thesis_id, entity_id, entity_role, year, period, city, university) |>
  anti_join(supervisions, by = c("thesis_id", "entity_id"))

homes <- jury |>
  inner_join(supervisions |> select(entity_id, year_supervision = year, home = city, home_university = university),
             by = "entity_id", relationship = "many-to-many") |>
  mutate(gap = abs(year_supervision - year)) |>
  filter(gap <= 10) |>
  count(thesis_id, entity_id, entity_role, home, home_university, wt = exp(-gap / 5), name = "weight") |>
  arrange(desc(weight), home_university) |>
  distinct(thesis_id, entity_id, entity_role, .keep_all = TRUE)

individuals <- readRDS(here(FR_cleaned_tables_path, "thesis_individual.rds")) |>
  as_tibble() |>
  select(entity_id, country_name)

juries <- jury |>
  left_join(homes, by = c("thesis_id", "entity_id", "entity_role")) |>
  left_join(individuals, by = "entity_id")
saveRDS(juries, here(geography_path, "juries.rds"))

#: 5) French places named in the titles ---------------------------------------------------------------

# Gazetteer: départements, former regions (the 22 regions of 1982-2015, closer to the vocabulary of the
# titles), towns and historical "pays". Names which are also common words, rivers or other places (Nord,
# Manche, Var, Lot, Nice, Tours, Valence...) need an explicit context ("dans l'Ain", "ville de Tours").
# Titles are matched in lower case, without accents.
departements <- request("https://geo.api.gouv.fr/departements") |>
  req_perform() |>
  resp_body_json() |>
  map_dfr(\(d) tibble(place = d$nom, code = d$code)) |>
  filter(nchar(code) == 2)

strict_departements <- c(
  ain = "(dans|de) l'ain\\b", aube = "(dans|de) l'aube\\b(?! d)", cher = "departement du cher|dans le cher\\b",
  lot = "departement du lot|dans le lot\\b", var = "\\b(dans le|du) var\\b", orne = "(dans|de) l'orne\\b",
  nord = "departement du nord\\b", manche = "departement de la manche|dans la manche\\b",
  somme = "departement de la somme|dans la somme\\b", creuse = "departement de la creuse|dans la creuse\\b",
  loire = "(departement de|dans) la loire\\b(?![- ])", vienne = "(departement de|dans) la vienne\\b|haute[- ]vienne",
  oise = "(dans|de) l'oise\\b", eure = "(dans|de) l'eure\\b(?![- ]et)", marne = "(dans|de) la marne\\b(?![- ]la)",
  indre = "(dans|de) l'indre\\b(?![- ]et)", rhone = "departement du rhone\\b|dans le rhone\\b",
  paris = "(?!)" # never: Paris is in the list of towns
)
as_key <- function(x) str_remove_all(to_ascii(x), "[^a-z]")
as_pattern <- function(x) paste0("\\b", str_replace_all(to_ascii(x), "[-' ]", "[-' ]"), "\\b")

centroids <- function(nuts) {
  points <- suppressWarnings(st_coordinates(st_point_on_surface(nuts)))
  tibble(nuts_name = nuts$NAME_LATN, lon = points[, 1], lat = points[, 2])
}
nuts_2 <- centroids(gisco_get_nuts(year = "2021", nuts_level = 2, country = "FR", resolution = "10", epsg = "4326"))
nuts_3 <- centroids(gisco_get_nuts(year = "2021", nuts_level = 3, country = "FR", resolution = "10", epsg = "4326"))

gazetteer_departements <- departements |>
  mutate(key = as_key(place),
         pattern = coalesce(strict_departements[key], as_pattern(place))) |>
  inner_join(nuts_3 |> mutate(key = as_key(nuts_name)), by = "key") |>
  transmute(place, type = "département", pattern, lon, lat)

gazetteer_regions <- tribble(
  ~place, ~nuts, ~pattern,
  "Alsace", "Alsace", "\\balsace|alsacien",
  "Aquitaine", "Aquitaine", "\\baquitaine|sud[- ]ouest (de la france|francais)",
  "Auvergne", "Auvergne", "\\bauvergne\\b(?![- ]rh)|auvergnat",
  "Bourgogne", "Bourgogne", "\\bbourgogne\\b|bourguignon",
  "Brittany", "Bretagne", "(?<!grande[- ])\\bbretagne\\b|\\bbreton(s|ne|nes)?\\b",
  "Centre-Val de Loire", "Centre", "centre[- ]val de loire|region centre\\b",
  "Champagne-Ardenne", "Champagne", "\\bchampagne\\b|champenois",
  "Corsica", "Corse", "\\bcorses?\\b",
  "Franche-Comté", "Franche", "franche[- ]comte",
  "Languedoc-Roussillon", "Languedoc", "languedoc|roussillon",
  "Limousin", "Limousin", "\\blimousin",
  "Lorraine", "Lorraine", "\\blorraine?s?\\b",
  "Midi-Pyrénées", "Midi", "midi[- ]pyrenees",
  "Nord-Pas-de-Calais", "Nord-Pas", "nord[- ]pas[- ]de[- ]calais",
  "Basse-Normandie", "Basse-N", "basse[- ]normandie",
  "Haute-Normandie", "Haute-N", "haute[- ]normandie",
  "Pays de la Loire", "Pays de la", "pays de la loire",
  "Picardie", "Picardie", "\\bpicard(ie|e|s|es)?\\b",
  "Poitou-Charentes", "Poitou", "\\bpoitou",
  "Provence-Alpes-Côte d'Azur", "Provence", "provence|provencal|cote d'azur|\\bpaca\\b",
  "Rhône-Alpes", "Rh.ne-Alpes", "rhone[- ]alpes",
  "Paris region", "le.de.France", "ile[- ]de[- ]france|(region|agglomeration|banlieue) parisienne|bassin parisien"
) |>
  mutate(row = map_int(nuts, \(x) which(str_detect(nuts_2$nuts_name, x))[1]),
         type = "region", lon = nuts_2$lon[row], lat = nuts_2$lat[row]) |>
  select(place, type, pattern, lon, lat)

towns <- c("Paris", "Marseille", "Lyon", "Toulouse", "Nantes", "Montpellier", "Strasbourg", "Bordeaux", "Lille",
           "Rennes", "Reims", "Saint-Étienne", "Le Havre", "Toulon", "Grenoble", "Dijon", "Angers", "Nîmes",
           "Clermont-Ferrand", "Aix-en-Provence", "Brest", "Limoges", "Amiens", "Perpignan", "Metz", "Besançon",
           "Orléans", "Rouen", "Mulhouse", "Caen", "Nancy", "Roubaix", "Tourcoing", "Dunkerque", "Avignon",
           "Poitiers", "Versailles", "Pau", "La Rochelle", "Cannes", "Antibes", "Calais", "Béziers", "Colmar",
           "Bourges", "Quimper", "Valence", "Troyes", "Lorient", "Chambéry", "Niort", "Sète", "Saint-Nazaire",
           "Saint-Malo", "Bayonne", "Cognac", "Roquefort-sur-Soulzon", "Le Creusot", "Lourdes", "Millau", "Cholet", "Elbeuf",
           "Fougères", "Romans-sur-Isère", "Mazamet", "Castres", "Thiers", "Oyonnax", "Grasse", "Annecy",
           "Fos-sur-Mer", "Boulogne-sur-Mer", "Saint-Denis", "Nice", "Tours", "Le Mans", "Carcassonne",
           "Narbonne", "Tarbes", "Cherbourg-en-Cotentin", "Dieppe")
strict_towns <- c(
  "Nice" = "(a|de|ville de|agglomeration de|region de|port de) nice\\b|nicois", "Tours" = "(a|de|ville de) tours\\b",
  "Valence" = "valence \\(drome|(agglomeration|ville) de valence", "Saint-Denis" = "saint-denis(?! de)",
  "Romans-sur-Isère" = "romans-sur-isere", "Brest" = "\\bbrest\\b(?!-litovsk)",
  # the place of defence is sometimes written at the beginning of an old title
  "Paris" = "(?<!universite de )\\bparis\\b|\\bparisien(?!ne)", "Lyon" = "\\blyon\\b|lyonnais",
  "Marseille" = "marseille|marseillais", "Bordeaux" = "\\bbordeaux\\b|bordelais",
  "Grenoble" = "grenoble|grenoblois", "Toulouse" = "toulouse|toulousain", "Lille" = "\\blille\\b|lillois",
  "Saint-Étienne" = "saint[- ]etienne|stephanois", "Thiers" = "coutellerie.* thiers\\b",
  "Cherbourg-en-Cotentin" = "cherbourg", "Roquefort-sur-Soulzon" = "\\broquefort\\b",
  "Nantes" = "\\bnantes\\b|nantais", "Sète" = "(a|de|port de) (sete|cette)$",
  "Calais" = "(?<!pas[- ]de[- ])\\bcalais", # not the département
  # railway companies (Paris-Lyon-Méditerranée, Paris à Orléans) are national firms
  "Orléans" = "(?<!paris[- ]a[- ])(?<!paris[- ])(?<!fer d')(?<!compagnie d')\\borleans\\b"
)
gazetteer_towns <- map_dfr(towns, get_town) |>
  transmute(place = name, type = "town", pattern = coalesce(strict_towns[name], as_pattern(name)), lon, lat)

# Historical or natural areas, located by a town in their centre
gazetteer_areas <- tribble(
  ~place, ~near, ~pattern,
  "Dauphiné", "Grenoble", "dauphin(e|ois)\\b", "Béarn", "Pau", "\\bbearn",
  "Basque Country", "Bayonne", "pays basque|cote basque", "Gascogne", "Auch", "gascogne",
  "Flanders", "Lille", "\\bflandres?\\b(?! belge)", "Anjou", "Angers", "\\banjou\\b|angevin",
  "Touraine", "Tours", "touraine", "Berry", "Bourges", "\\bberry\\b|berrichon",
  "Beauce", "Chartres", "\\bbeauce\\b", "Sologne", "Romorantin-Lanthenay", "sologne",
  "Camargue", "Arles", "camargue", "Beaujolais", "Villefranche-sur-Saône", "beaujolais",
  "Forez", "Montbrison", "\\bforez\\b", "Velay", "Le Puy-en-Velay", "velay",
  "Rouergue", "Rodez", "rouergue", "Quercy", "Cahors", "quercy", "Périgord", "Périgueux", "perigord",
  "Bresse", "Bourg-en-Bresse", "\\bbresse\\b|bressan", "Morvan", "Autun", "morvan",
  "Normandy", "Caen", "(?<!basse[- ])(?<!haute[- ])\\bnormandie\\b|\\bnormande?s?\\b",
  "Savoy", "Chambéry", "\\bsavoie\\b|savoyard", "Cévennes", "Alès", "cevennes|cevenol",
  "Causses", "Millau", "\\bcausses?\\b", "Médoc", "Pauillac", "medoc"
) |>
  mutate(town = map(near, get_town)) |>
  unnest(town, names_sep = "_") |>
  transmute(place, type = "area", pattern, lon = town_lon, lat = town_lat)

gazetteer <- bind_rows(gazetteer_towns, gazetteer_departements, gazetteer_areas, gazetteer_regions) |>
  mutate(rank = row_number()) # from the most to the least precise type

texts <- readRDS(here(FR_cleaned_tables_path, "thesis_text.rds")) |>
  as_tibble() |>
  filter(language == "fr") |>
  distinct(thesis_id, text_type, .keep_all = TRUE) |>
  select(thesis_id, text_type, text) |>
  pivot_wider(names_from = text_type, values_from = text) |>
  filter(!is.na(title)) |>
  inner_join(theses, by = "thesis_id")
write_parquet(texts, here(geography_path, "texts.parquet"))

ascii_titles <- to_ascii(texts$title)
titles_places <- map_dfr(seq_len(nrow(gazetteer)), \(i) {
  hit <- str_detect(ascii_titles, gazetteer$pattern[i])
  tibble(thesis_id = texts$thesis_id[hit], rank = i)
}) |>
  # One place per thesis: the most precise one
  slice_min(rank, by = thesis_id, with_ties = FALSE) |>
  left_join(gazetteer |> select(-pattern), by = "rank") |>
  left_join(texts |> select(thesis_id, title, year, period, city), by = "thesis_id") |>
  inner_join(cities |> select(city, city_lon = lon, city_lat = lat), by = "city") |>
  mutate(km = distance_km(city_lat, city_lon, lat, lon)) |>
  select(-rank)
saveRDS(titles_places, here(geography_path, "titles_places.rds"))
cli_alert_success("{nrow(titles_places)} titles name a French place.")

#: 5 bis) Foreign countries named in the titles -------------------------------------------------------

# `countries.csv` gives a regular expression for each country (names, adjectives, former names such as
# Dahomey or Haute-Volta) and its continent. A title can name several countries. Turkey and Russia are
# counted in Asia and in Europe. Words for a whole continent ("Afrique", "pays en développement") are not
# counted: we only measure the countries.
countries <- read_csv(here("application", "geography", "countries.csv"), show_col_types = FALSE)
plain_titles <- str_replace_all(ascii_titles, "’", "'")
titles_countries <- map_dfr(seq_len(nrow(countries)), \(i) {
  hit <- str_detect(plain_titles, countries$pattern[i])
  tibble(thesis_id = texts$thesis_id[hit], country = countries$country[i], continent = countries$continent[i])
}) |>
  left_join(texts |> select(thesis_id, title, year, period, city), by = "thesis_id")
saveRDS(titles_countries, here(geography_path, "titles_countries.rds"))
cli_alert_success("{n_distinct(titles_countries$thesis_id)} titles name a foreign country.")

# Two other measures of the international links, to compare Paris and the provinces: the country of the author
# recorded by IdRef (known for about 85% of the authors since 2000, and for fewer of them before: not usable),
# and the joint theses with another university ("cotutelle"), which is most often foreign.
author_countries <- readRDS(here(FR_cleaned_tables_path, "thesis_edge.rds")) |>
  as_tibble() |>
  filter(entity_role == "author") |>
  distinct(thesis_id, entity_id) |>
  left_join(readRDS(here(FR_cleaned_tables_path, "thesis_individual.rds")) |> as_tibble() |>
              distinct(entity_id, .keep_all = TRUE) |> select(entity_id, author_country = country_name), by = "entity_id") |>
  distinct(thesis_id, .keep_all = TRUE)
joint_theses <- readRDS(here(FR_cleaned_tables_path, "thesis_edge.rds")) |>
  as_tibble() |>
  filter(entity_role == "institution_cotutelle") |>
  distinct(thesis_id)
theses |>
  select(thesis_id, city, year, period) |>
  left_join(author_countries |> select(thesis_id, author_country), by = "thesis_id") |>
  mutate(joint = thesis_id %in% joint_theses$thesis_id) |>
  saveRDS(here(geography_path, "authors_country.rds"))

#: 6) Neighbours in the language space ----------------------------------------------------------------

# To run after `embed_texts.py`. For each thesis: its 20 nearest theses (cosine similarity of the
# embeddings) among those defended at most four years before or after, except those with a supervisor in
# common. `expected` is what we would get if the 20 neighbours were drawn at random from the same pool.
# The window controls for the change of topics over time; the exclusion of the same supervisors makes
# sure that a "local" topic is shared by several professors, and is not the speciality of one of them.
n_neighbours <- 20
window <- 4

read_npy <- function(file) { # float32 matrix written by numpy -> one column per document
  connection <- file(file, "rb")
  on.exit(close(connection))
  readBin(connection, "raw", 8)
  header_length <- readBin(connection, "integer", 1, size = 2, signed = FALSE, endian = "little")
  header <- readChar(connection, header_length)
  dims <- as.integer(str_match(header, "\\((\\d+), (\\d+)\\)")[2:3])
  matrix(readBin(connection, "numeric", prod(dims), size = 4), nrow = dims[2])
}

find_neighbours <- function(embeddings, documents) {
  supervisors <- split(supervisions$entity_id, supervisions$thesis_id)[documents$thesis_id]
  results <- vector("list", nrow(documents))
  for (y in sort(unique(documents$year))) {
    queries <- which(documents$year == y)
    pool <- which(abs(documents$year - y) <= window)
    if (length(pool) < 3 * n_neighbours) next
    similarity <- crossprod(embeddings[, pool], embeddings[, queries, drop = FALSE])
    for (j in seq_along(queries)) {
      i <- queries[j]
      excluded <- pool == i
      if (!is.null(supervisors[[i]])) {
        excluded <- excluded | map_lgl(supervisors[pool], \(s) any(s %in% supervisors[[i]]))
      }
      scores <- similarity[, j]
      scores[excluded] <- -Inf
      nearest <- pool[order(scores, decreasing = TRUE)[seq_len(n_neighbours)]]
      available <- table(documents$city[pool[!excluded]])
      observed <- table(factor(documents$city[nearest], levels = names(available)))
      results[[i]] <- tibble(thesis_id = documents$thesis_id[i], neighbour_city = names(available),
                             observed = as.numeric(observed),
                             expected = n_neighbours * as.numeric(available) / sum(available))
    }
  }
  bind_rows(results) |> left_join(documents, by = "thesis_id")
}

# "titles_bge" is the check with a larger model, not used in the figures
for (corpus in c("titles", "abstracts", "titles_bge")) {
  embeddings_file <- here(geography_path, glue("embeddings_{corpus}.npy"))
  if (!file.exists(embeddings_file)) {
    cli_alert_warning("No embeddings for the {corpus}: run {.file embed_texts.py} first.")
    next
  }
  documents <- read_csv(here(geography_path, glue("embeddings_{corpus}_ids.csv")), show_col_types = FALSE) |>
    left_join(theses, by = "thesis_id")
  find_neighbours(read_npy(embeddings_file), documents) |>
    saveRDS(here(geography_path, glue("neighbours_{corpus}.rds")))
  cli_alert_success("Neighbours computed for the {corpus}.")
}

# An example for the text: the nearest theses of one thesis, computed as above
example_id <- Sys.getenv("EXAMPLE_THESIS", "2012MON10023")
documents <- read_csv(here(geography_path, "embeddings_titles_ids.csv"), show_col_types = FALSE) |>
  left_join(texts |> select(thesis_id, title, year, city), by = "thesis_id")
embeddings <- read_npy(here(geography_path, "embeddings_titles.npy"))
example <- which(documents$thesis_id == example_id)
example_supervisors <- supervisions$entity_id[supervisions$thesis_id == example_id]
same_supervisor <- supervisions$thesis_id[supervisions$entity_id %in% example_supervisors]
documents |>
  mutate(similarity = as.numeric(crossprod(embeddings, embeddings[, example]))) |>
  filter(abs(year - year[example]) <= window, thesis_id == example_id | !thesis_id %in% same_supervisor) |>
  slice_max(similarity, n = n_neighbours + 1) |>
  saveRDS(here(geography_path, "example_neighbours.rds"))

#: 7) The cities in the language space ----------------------------------------------------------------

# Each city is placed at the mean point (centroid) of the embeddings of its theses, in three periods, to see
# which cities come closer and which move away.
#   - Titles and abstracts, since 1985. With the titles alone, Toulouse looks very far from everyone since
#     2015, because of generic titles ("Essais en économie publique"): a matter of format, not of subject.
#     The titles (two models) are only used to check the direction of the changes.
#   - The mean of each year is removed, so that a city does not "move" only because economics changes.
#   - A centroid based on few theses is far from the others by chance only, and a supervisor with many
#     students can pull a small city. The squared distances are corrected for this noise, with a variance
#     computed by supervisor. The standard errors come from a bootstrap on supervisors.
#   - The distances are measured in the whole space (384 dimensions). The two-dimensional map (a principal
#     component analysis of the centroids) only serves to look at them.
city_space_of <- function(corpus, n_draws = 200) {
  documents <- read_csv(here(geography_path, glue("embeddings_{corpus}_ids.csv")), show_col_types = FALSE) |>
    left_join(theses, by = "thesis_id") |>
    left_join(supervisions |> distinct(thesis_id, .keep_all = TRUE) |> select(thesis_id, supervisor = entity_id), by = "thesis_id") |>
    mutate(supervisor = coalesce(supervisor, thesis_id),
           period = cut(year, c(1984, 1999, 2014, 2026), c("1985-1999", "2000-2014", "2015-2026")))
  kept <- !is.na(documents$period)
  vectors <- t(read_npy(here(geography_path, glue("embeddings_{corpus}.npy"))))[kept, ]
  documents <- documents[kept, ]
  for (y in unique(documents$year)) {
    rows <- documents$year == y
    vectors[rows, ] <- sweep(vectors[rows, , drop = FALSE], 2, colMeans(vectors[rows, , drop = FALSE]))
  }
  # Cities with at least 40 theses in each of the three periods
  points <- documents |> count(city, period) |> filter(n >= 40) |> filter(n() == 3, .by = city) |> arrange(city, period)
  groups <- pmap(points, \(city, period, n) {
    rows <- which(documents$city == city & documents$period == period)
    list(sums = rowsum(vectors[rows, ], documents$supervisor[rows]), sizes = as.vector(table(documents$supervisor[rows])))
  })
  centroid <- function(group) colSums(group$sums) / sum(group$sizes)
  centroids <- do.call(rbind, map(groups, centroid))
  noise <- map_dbl(groups, \(group) {
    k <- length(group$sizes)
    sum((group$sums - outer(group$sizes, centroid(group)))^2) / sum(group$sizes)^2 * k / (k - 1)
  })
  squared <- function(x) as.matrix(dist(x))^2
  distances <- squared(centroids) - outer(noise, noise, "+")
  draws <- replicate(n_draws, squared(do.call(rbind, map(groups, \(group) {
    i <- sample(length(group$sizes), replace = TRUE)
    centroid(list(sums = group$sums[i, , drop = FALSE], sizes = group$sizes[i]))
  }))))

  pairs <- expand_grid(i = seq_len(nrow(points)), j = seq_len(nrow(points))) |>
    filter(points$period[i] == points$period[j], points$city[i] < points$city[j]) |>
    mutate(a = points$city[i], b = points$city[j], period = points$period[i], distance = distances[cbind(i, j)])
  unit <- mean(pairs$distance) # distances are expressed in the mean distance between two cities
  wide <- pairs |> select(a, b, period, i, j) |> pivot_wider(names_from = period, values_from = c(i, j))
  change_se <- pmap_dbl(wide, \(...) {
    w <- list(...)
    sd(draws[w[["i_2015-2026"]], w[["j_2015-2026"]], ] - draws[w[["i_1985-1999"]], w[["j_1985-1999"]], ]) / unit
  })
  mean_draws <- map(levels(points$period), \(p) {
    rows <- pairs |> filter(period == p)
    apply(draws, 3, \(d) mean(d[cbind(rows$i, rows$j)])) / unit
  })
  # Stability: is a city, among all the cities of the next period, closest to itself?
  itself <- map(1:2, \(step) {
    now <- which(as.integer(points$period) == step)
    after <- which(as.integer(points$period) == step + 1)
    points$city[after][apply(distances[now, after], 1, which.min)] == points$city[now]
  }) |> unlist()
  pca <- prcomp(centroids)
  list(points = points |> mutate(x = pca$x[, 1], y = pca$x[, 2], to_centre = (rowSums(centroids^2) - noise) / unit),
       variance = summary(pca)$importance[2, 1:2],
       itself = itself,
       pairs = pairs |> mutate(distance = distance / unit) |> select(a, b, period, distance),
       changes = wide |> transmute(a, b, se = change_se),
       mean_se = tibble(period = levels(points$period), se = map_dbl(mean_draws, sd)),
       # position of each thesis on the two axes, to find the words which describe them
       theses = tibble(thesis_id = documents$thesis_id, x = as.vector(sweep(vectors, 2, pca$center) %*% pca$rotation[, 1]),
                       y = as.vector(sweep(vectors, 2, pca$center) %*% pca$rotation[, 2])))
}
set.seed(1985)
c(abstracts = "abstracts", titles = "titles", titles_bge = "titles_bge") |>
  map(city_space_of) |>
  saveRDS(here(geography_path, "city_space.rds"))
cli_alert_success("Position of the cities in the language space computed.")
