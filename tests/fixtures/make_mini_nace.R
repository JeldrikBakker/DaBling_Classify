# Generates tests/fixtures/mini_nace.parquet (and mini_nace_population.parquet): a synthetic mini-NACE dataset for
# offline tests. Run once: Rscript tests/fixtures/make_mini_nace.R
#
# v2 (task 15 part A, item 2). v1 drew every activity text from one or two fixed phrases per division, so every test
# text occurred in train and the fixture was trivially separable. v2:
#   - per division a pool of phrases built from division words AND words shared across divisions ("salg", "drift",
#     "tjenester", ...), so classes overlap in vocabulary;
#   - train draws from the first 14 phrases of a division, test from phrases 13-20: most test texts do NOT occur in
#     train (phrases 13-14 do), and the 8 deliberate verbatim cross-split duplicates of v1 are kept;
#   - texts repeat within a split (text units with weight > 1 still exist);
#   - one class with no words: division "99" has no title that survives tokenisation ("-" in nb, NA in en);
#   - one text carried by two divisions in train (a label distribution) and by three test records;
#   - one test text with no known words ("Zyxqv blorftande kvempel.");
#   - an unlabelled population (mini_nace_population.parquet: orgnr, the two text columns, no label), for the intake
#     role "unlabelled" (the coding / audit-from-population path is task 15 part A2).
# ~600 labelled records, 8 divisions, one rare division ("99").
suppressMessages({library(arrow); library(data.table)})
set.seed(42)

divs <- c("01","10","41","47","62","68","86","99")
titles_nb <- c("01"="Jordbruk","10"="Naeringsmidler","41"="Bygging av hus",
               "47"="Butikkhandel","62"="IT-tjenester","68"="Eiendom",
               "86"="Helsetjenester","99"="-")
titles_en <- c("01"="Agriculture","10"="Food products","41"="Construction of buildings",
               "47"="Retail trade","62"="IT services","68"="Real estate",
               "86"="Health services","99"="International organisations")
words <- list(
  "01"=c("korn","husdyr","planter","melk","gartneri","skog","potet","frukt"),
  "10"=c("bakervarer","fisk","kjott","meieri","brod","pakking","foredling","konserver"),
  "41"=c("bygninger","boliger","naeringsbygg","tomrer","rehabilitering","hus","oppforing","prosjekter"),
  "47"=c("klaer","dagligvarer","sko","butikk","nettbutikk","leker","interior","kiosk"),
  "62"=c("programvare","konsulent","apper","nettsider","systemer","data","drift av servere","utvikling"),
  "68"=c("eiendom","leiligheter","naeringslokaler","forvaltning","utleie","kjop","tomter","borettslag"),
  "86"=c("legetjenester","fysioterapi","rehabilitering","tannlege","psykolog","klinikk","helse","pleie"),
  "99"=c("bistand","internasjonal","organisasjon","ambassade","humanitaer","samarbeid","utvikling","hjelp"))
shared <- c("salg","drift","tjenester","produksjon","utleie","konsulent","handel","service")
phrases <- lapply(divs, function(d) { w <- words[[d]]
  unique(vapply(seq_len(40), function(i) { a <- sample(w, 2); s <- if (runif(1) < 0.45) paste(" og", sample(shared, 1)) else ""
    paste0(toupper(substr(a[1], 1, 1)), substr(a[1], 2, nchar(a[1])), " ", sample(c("og", "av", "med"), 1), " ", a[2], s, ".") }, ""))[1:20] })
names(phrases) <- divs
stopifnot(all(lengths(phrases) == 20L), !anyNA(unlist(phrases)))
nper <- c("01"=90,"10"=80,"41"=95,"47"=110,"62"=85,"68"=80,"86"=55,"99"=6)

set.seed(7)
rows <- rbindlist(lapply(divs, function(d) {
  n <- nper[[d]]; code <- paste0(d, ".", sprintf("%02d", sample(1:3, n, replace = TRUE)))
  split <- if (d == "99") rep(c("train", "test"), length.out = n) else ifelse(runif(n) < 0.7, "train", "test")
  act <- ifelse(split == "train", sample(phrases[[d]][1:14], n, replace = TRUE), sample(phrases[[d]][13:20], n, replace = TRUE))
  data.table(div2 = d, nace_21_code = code, company_activity = act,
             company_purpose = ifelse(runif(n) < 0.3, "", paste("Formaal:", act)),
             nace_21_name_nb = titles_nb[[d]], nace_21_name_en = titles_en[[d]], split = split)
}))
rows[, orgnr := sprintf("F%05d", .I)]

# explicit verbatim cross-split duplicates (v1 kept): the seen/unseen flag has known TRUE cases
train_idx <- which(rows$split == "train")[1:8]; test_idx <- which(rows$split == "test")[1:8]
rows[test_idx, company_activity := rows$company_activity[train_idx]]
# texts with a label distribution (v2 rule 2; the health check's "inconsistent" flag): one division-01 phrase also carried
# by 5 train records of division 68, and by 3 test records of division 01
amb <- phrases[["01"]][1]; rows[which(rows$split == "train" & rows$div2 == "68")[1:5], company_activity := amb]
rows[which(rows$split == "test" & rows$div2 == "01")[10:12], company_activity := amb]
# one test text with no known words (in no class text and no train text)
nk <- which(rows$split == "test" & rows$div2 == "47")[5]; rows[nk, `:=`(company_activity = "Zyxqv blorftande kvempel.", company_purpose = "")]
# one English title deliberately missing (mirrors the real "00.00" case); with nb "-" division 99 has no title words
rows[div2 == "99", nace_21_name_en := NA_character_]

setcolorder(rows, c("orgnr","company_activity","company_purpose","nace_21_code","nace_21_name_nb","nace_21_name_en","div2","split"))
out <- "tests/fixtures/mini_nace.parquet"; write_parquet(rows, out)
tr <- rows[split == "train"]; te <- rows[split == "test"]
cat("wrote", out, "rows:", nrow(rows), "divisions:", length(unique(rows$div2)), "train:", nrow(tr), "test:", nrow(te),
    "| test texts in train:", sum(te$company_activity %in% tr$company_activity), "of", nrow(te), "\n")

# the unlabelled population: no label columns; texts from every phrase of every division (seen and unseen)
set.seed(11)
pd <- sample(divs[divs != "99"], 150, replace = TRUE, prob = nper[divs != "99"])
pop <- data.table(orgnr = sprintf("P%05d", seq_along(pd)), company_activity = vapply(pd, function(d) sample(phrases[[d]], 1), ""))
pop[, company_purpose := ifelse(runif(.N) < 0.3, "", paste("Formaal:", company_activity))]
po <- "tests/fixtures/mini_nace_population.parquet"; write_parquet(pop, po)
cat("wrote", po, "rows:", nrow(pop), "unique texts:", uniqueN(pop$company_activity), "\n")
