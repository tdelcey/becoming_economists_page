package_list <- c("pacman", #loading packages
                  "here", # building clearer paths
                  "tidyverse",
                  "cli", # for managing alerts and messages
                  "glue", # for string interpolation
                  "data.table",
                  "janitor", 
                  "stringi"
              )

for (p in package_list) {
  if (p %in% installed.packages() == FALSE) {
    install.packages(p, dependencies = TRUE)
  }
  library(p, character.only = TRUE)
}

# Number of threads used with data.table in percentage of total CPU
setDTthreads(percent = 70)

#### PATH ####

# The data live outside the repository, in a folder named "phd_data" shared
# through Nextcloud. Each author's machine is recognised from the working
# directory. Thomas's Linux machines use the Nextcloud copy (~/cloud); his other
# machines still point to the former Google Drive folder (a warning is raised
# below while the folder is not named "phd_data").
if (str_detect(getwd(), "agoutsmedt")) {
  data_path <- file.path(path.expand("~"), "Nextcloud/Research/data/phd_data")
} else if (str_detect(getwd(), "tdelcey")) {
  # Thomas, Linux machines: Nextcloud synced in ~/cloud
  data_path <- file.path(path.expand("~"), "cloud/data/phd_data")
} else if (str_detect(getwd(), "tunex")) {
  data_path <- file.path(path.expand("~"), "google_drive/Mon Drive/Phd_Project/data")
} else {
  # "Admin", "thomd" and any other machine
  data_path <- "G:/.shortcut-targets-by-id/1Lhjzr0rDBjblTPYh9PoVBsi_uupV9z8L/Phd_Project/data"
}

# Test mode: set the environment variable PHD_DATA_PATH to run the scripts on
# another copy of the data (e.g. a test folder whose raw_data/ links to the real
# one), so that a rerun never overwrites the shared intermediate or cleaned files.
if (nzchar(Sys.getenv("PHD_DATA_PATH"))) {
  data_path <- Sys.getenv("PHD_DATA_PATH")
  cli::cli_alert_warning("Test mode: PHD_DATA_PATH is set.")
}

cli::cli_alert_info("The path for data is {.path {data_path}}")
if (basename(data_path) != "phd_data") {
  cli::cli_warn(c(
    "The data folder should now be the shared Nextcloud folder {.val phd_data}.",
    "i" = "Current path: {.path {data_path}}.",
    "i" = "Update {.file paths_and_packages.R} with the path of your local copy of {.val phd_data}."
  ))
}
if (!dir.exists(data_path)) {
  cli::cli_warn("The data folder {.path {data_path}} does not exist on this machine.")
}

# data type
raw_data_path <- here(data_path, "raw_data")
intermediate_data_path <- here(data_path, "intermediate_data")
# Vectors of the titles of all the countries (pipeline/embeddings/): computed once, used by the posts and the map
embeddings_path <- here(intermediate_data_path, "embeddings")

# country
US_raw_data_path <- here(raw_data_path, "US")
US_intermediate_data_path <- here(intermediate_data_path, "US")

UK_raw_data_path <- here(raw_data_path, "UK")
UK_intermediate_data_path <- here(intermediate_data_path, "UK")

FR_raw_data_path <- here(raw_data_path, "FR")
FR_intermediate_data_path <- here(intermediate_data_path, "FR")

BE_raw_data_path <- here(raw_data_path, "BE")
BE_intermediate_data_path <- here(intermediate_data_path, "BE")

# database
US_txt_raw_data_path <- here(US_raw_data_path, "AEA_JEL", "txt")
US_txt_intermediate_data_path <- here(US_intermediate_data_path, "txt")

US_pq_raw_data_path <- here(US_raw_data_path, "proquest")

# AEA/JEL lists of dissertations (1905-2026): the PDFs, and what Claude reads
# on each page (US/R/aea_pdf/1_pdf_to_json.R, one JSON file per page)
US_aea_pdf_path <- here(US_raw_data_path, "AEA_JEL", "pdf_original")
US_aea_json_path <- here(US_intermediate_data_path, "pages_json")
# Tidy US tables: CSV and codebook in cleaned_data/US (US.duckdb in databases/, US_duckdb_path, below),
# with the decisions of the disambiguation in cleaned_data/US/disambiguation/
US_cleaned_data_path <- here(data_path, "cleaned_data/US") # published files only
# Published files written by a run, moved to US_cleaned_data_path by update_database("US")
# once the sanity check has passed
US_staging_path <- here(US_intermediate_data_path, "staging")
# Final US tables as .rds (typed), as for France: read these in R
US_cleaned_tables_path <- here(US_intermediate_data_path, "cleaned_tables")

# Dissertation records of the university libraries and repositories listed in
# US/R/library_records/sources.csv: pages as harvested (one
# folder per source), and the tables made from them
US_library_raw_path <- here(US_raw_data_path, "library_records")
US_library_intermediate_path <- here(US_intermediate_data_path, "library_records")

# API keys: one text file per service (anthropic.txt...), outside the
# repository and the data folder; set API_KEYS_PATH if yours are elsewhere
api_keys_path <- Sys.getenv("API_KEYS_PATH", file.path(path.expand("~"), "cloud", "data", "api_keys"))

UK_ethos_raw_data_path <- here(UK_raw_data_path, "ethos")
UK_ethos_intermediate_data_path <- here(UK_intermediate_data_path, "ethos")
# Scores of the economics model (UK/R/scoring_economics.R): read, never written, by the steps
UK_economics_model_path <- here(UK_intermediate_data_path, "economics_model")
UK_cleaned_data_path <- here(data_path, "cleaned_data/UK") # published files only
# Final UK tables as .rds (typed); published files of a run, before update_database("UK") moves them
UK_cleaned_tables_path <- here(UK_intermediate_data_path, "cleaned_tables")
UK_staging_path <- here(UK_intermediate_data_path, "staging")

FR_thesefr_raw_data_path <- here(FR_raw_data_path, "these_fr")
FR_thesefr_intermediate_data_path <- here(FR_intermediate_data_path, "these_fr")

FR_sudoc_raw_data_path <- here(FR_raw_data_path, "sudoc")
FR_sudoc_intermediate_data_path <- here(FR_intermediate_data_path, "sudoc")

FR_cleaned_data_path <- here(data_path, "cleaned_data/FR") # published files (.csv) only
# Final French tables as .rds (typed), from which the .csv and the .duckdb are written
FR_cleaned_tables_path <- here(FR_intermediate_data_path, "cleaned_tables")

# National DuckDB databases (one file per country)
databases_path <- here(data_path, "databases")
FR_duckdb_path <- here(databases_path, "FR.duckdb")
US_duckdb_path <- here(databases_path, "US.duckdb") # published with the .csv, next to FR.duckdb
UK_duckdb_path <- here(databases_path, "UK.duckdb")

# Belgium (French-speaking universities): Periscops (FNRS aggregator) is the
# census of doctoral theses; each university repository gives the detailed
# metadata (DIAL for UCLouvain, DI-fusion for ULB, ORBi for ULiège, ORBi UMONS,
# the UNamur research portal).
BE_periscops_raw_data_path <- here(BE_raw_data_path, "periscops")
BE_periscops_intermediate_data_path <- here(BE_intermediate_data_path, "periscops")
# One folder per university repository (dial, difusion, orbi, orbi_umons, unamur)
BE_dial_raw_data_path <- here(BE_raw_data_path, "dial")
BE_dial_intermediate_data_path <- here(BE_intermediate_data_path, "dial")
BE_orbi_raw_data_path <- here(BE_raw_data_path, "orbi")
BE_orbi_intermediate_data_path <- here(BE_intermediate_data_path, "orbi")
BE_orbi_umons_raw_data_path <- here(BE_raw_data_path, "orbi_umons")
BE_orbi_umons_intermediate_data_path <- here(BE_intermediate_data_path, "orbi_umons")
BE_difusion_raw_data_path <- here(BE_raw_data_path, "difusion")
BE_difusion_intermediate_data_path <- here(BE_intermediate_data_path, "difusion")
BE_unamur_raw_data_path <- here(BE_raw_data_path, "unamur")
BE_unamur_intermediate_data_path <- here(BE_intermediate_data_path, "unamur")
# Dutch-speaking universities (no census like Periscops): one folder per
# repository (ugent = UGent Biblio, lirias = KU Leuven Lirias, irua = UAntwerpen)
BE_ugent_raw_data_path <- here(BE_raw_data_path, "ugent")
BE_ugent_intermediate_data_path <- here(BE_intermediate_data_path, "ugent")
BE_lirias_raw_data_path <- here(BE_raw_data_path, "lirias")
BE_lirias_intermediate_data_path <- here(BE_intermediate_data_path, "lirias")
BE_irua_raw_data_path <- here(BE_raw_data_path, "irua")
BE_irua_intermediate_data_path <- here(BE_intermediate_data_path, "irua")
BE_vub_raw_data_path <- here(BE_raw_data_path, "vub")
BE_vub_intermediate_data_path <- here(BE_intermediate_data_path, "vub")
# Saint-Louis Bruxelles: the faculty's own list of its doctors (usl), for the
# theses never deposited in DIAL
BE_usl_raw_data_path <- here(BE_raw_data_path, "usl")
BE_usl_intermediate_data_path <- here(BE_intermediate_data_path, "usl")

# Records read in the raw pages by the collection scripts (one row per value): costly to
# rebuild, read and never written by the steps (linked in the test copy, BE/R/steps.R)
BE_parsed_records_path <- here(BE_intermediate_data_path, "parsed_records")

BE_cleaned_data_path <- here(data_path, "cleaned_data/BE") # published files only
# Final Belgian tables as .rds (typed); published files of a run, before update_database("BE") moves them
BE_cleaned_tables_path <- here(BE_intermediate_data_path, "cleaned_tables")
BE_staging_path <- here(BE_intermediate_data_path, "staging")
BE_duckdb_path <- here(databases_path, "BE.duckdb")
