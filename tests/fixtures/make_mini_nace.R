# Generates tests/fixtures/mini_nace.parquet: a synthetic mini-NACE dataset for offline
# tests. ~600 docs, 8 divisions, deliberate duplicates across train/test, one rare
# division ("99"). Run once: Rscript tests/fixtures/make_mini_nace.R
suppressMessages({library(arrow); library(data.table)})
set.seed(42)

divs <- c("01","10","41","47","62","68","86","99")
titles_nb <- c("01"="Jordbruk","10"="Naeringsmidler","41"="Bygging av hus",
               "47"="Butikkhandel","62"="IT-tjenester","68"="Eiendom",
               "86"="Helsetjenester","99"="Internasjonale organisasjoner")
titles_en <- c("01"="Agriculture","10"="Food products","41"="Construction of buildings",
               "47"="Retail trade","62"="IT services","68"="Real estate",
               "86"="Health services","99"="International organisations")
acts <- list(
  "01"=c("Dyrking av korn.","Planteproduksjon og husdyrhold."),
  "10"=c("Produksjon av bakervarer.","Foredling av fisk."),
  "41"=c("Oppforing av bygninger.","Bygging av boliger og naeringsbygg."),
  "47"=c("Butikkhandel med klaer.","Salg av dagligvarer."),
  "62"=c("Utvikling av programvare.","IT-konsulentvirksomhet."),
  "68"=c("Utleie av fast eiendom.","Kjop og salg av eiendom."),
  "86"=c("Legetjenester.","Fysioterapi og rehabilitering."),
  "99"=c("Internasjonal bistandsvirksomhet.")
)
# rows per division (uneven; 99 is rare); ~600 total
nper <- c("01"=90,"10"=80,"41"=95,"47"=110,"62"=85,"68"=80,"86"=55,"99"=6)

rows <- rbindlist(lapply(divs, function(d) {
  n <- nper[[d]]
  code <- paste0(d, ".", sprintf("%02d", sample(1:3, n, replace = TRUE)))
  act  <- sample(acts[[d]], n, replace = TRUE)
  data.table(div2 = d, nace_21_code = code, company_activity = act,
             company_purpose = ifelse(runif(n) < 0.3, "", paste("Formaal:", act)),
             nace_21_name_nb = titles_nb[[d]], nace_21_name_en = titles_en[[d]])
}))
rows[, orgnr := sprintf("F%05d", .I)]

# split ~70/30; ensure the rare division appears in both train and test
set.seed(7)
rows[, split := ifelse(runif(.N) < 0.7, "train", "test")]
rows[div2 == "99", split := rep(c("train","test"), length.out = .N)]

# force explicit cross-split duplicates: copy a few train activity strings verbatim
# into test rows so the seen/unseen flag has known TRUE cases
train_idx <- which(rows$split == "train")[1:8]
test_idx  <- which(rows$split == "test")[1:8]
rows[test_idx, company_activity := rows$company_activity[train_idx]]

# one English title deliberately missing (mirrors the real "00.00" case)
rows[div2 == "99", nace_21_name_en := NA_character_]

setcolorder(rows, c("orgnr","company_activity","company_purpose",
                    "nace_21_code","nace_21_name_nb","nace_21_name_en","div2","split"))
out <- "tests/fixtures/mini_nace.parquet"
write_parquet(rows, out)
cat("wrote", out, "rows:", nrow(rows), "divisions:", length(unique(rows$div2)),
    "train:", sum(rows$split=="train"), "test:", sum(rows$split=="test"), "\n")
