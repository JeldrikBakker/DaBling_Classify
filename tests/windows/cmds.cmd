echo == README
cd
Rscript -e "cat(R.version.string, l10n_info()$`UTF-8`, '\n')"
echo == loop
cmd /c "for %%m in (M0a_majority M1_stem_maxcode) do @echo method %%m"
set M=data\processed\norway_nace\prep\manifest.json
git status --short
echo == case 1: file absent
copy %M% "%USERPROFILE%\norway_prep_manifest.json"
git restore --staged --worktree -- data/processed/norway_nace/prep/manifest.json
echo == case 2: old commit, file changed
git clone -q . ..\pulltest
cd ..\pulltest
git checkout -q -B main 34ca33a9
git log --oneline --diff-filter=D -- data/processed/norway_nace/prep/manifest.json
for /f %%c in ('git log --format^=%%H --diff-filter^=D -- data/processed/norway_nace/prep/manifest.json') do git reset -q --hard %%c~1
echo changed>> %M%
git status --short
git pull --ff-only origin task17-partEG
copy %M% "%USERPROFILE%\norway_prep_manifest.json"
git restore --staged --worktree -- data/processed/norway_nace/prep/manifest.json
git pull --ff-only origin task17-partEG
if exist %M% echo STILL THERE
copy "%USERPROFILE%\norway_prep_manifest.json" data\processed\norway_nace\prep\manifest.json
git status --short
type %M% | %SystemRoot%\System32\find.exe "changed"
echo == trial folder
mkdir runs\class_enrich\20261226_000000_norway_nace_trial
echo x> runs\class_enrich\20261226_000000_norway_nace_trial\a.txt
dir /b runs\class_enrich
rmdir /s /q runs\class_enrich\20261226_000000_norway_nace_trial
dir /b runs\class_enrich
git status --short --untracked-files=all cache/llm
echo == end
