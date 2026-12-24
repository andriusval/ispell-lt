#!/bin/bash
# Atsiunčia ataskaitos duomenis į nurodytą aplanką; failai su tinkama SHA-256 suma iš naujo nesiunčiami.
# Naudojimas: bash tools/ci/duomenys.sh APLANKAS
set -u
mkdir -p "$1" && cd "$1" || exit 1
nepavyko=0

# Nepavykęs šaltinis darbo nesustabdo: failas pašalinamas, o ataskaita jo skilties neparodo.
get() {
  if [ -f "$1" ] && echo "$3  $1" | sha256sum -c --status; then echo "$1: jau yra"; return; fi
  curl -fsSL --retry 5 --retry-all-errors --connect-timeout 20 -o "$1" "$2" && echo "$3  $1" | sha256sum -c && return
  echo "::warning::Nepavyko gauti $1"; rm -f "$1"; nepavyko=1
}

# MATAS v3 formų lentelė (vietoj 196 MB CoNLL-U archyvo): viešas Hugging Face rinkinys, prisegta versija.
get matas-formos.parquet https://huggingface.co/datasets/andriusval/matas-v3/resolve/e97320428759f326556d453e3f757b50b0b8c988/derived/formos.parquet 87d11ee2f6a0e51799ac96f032e64e7014e3c4badb763cbd9ccfa7779df19d15
# BLKT formos su šaltinių grupėmis ir metais: viešas Hugging Face rinkinys, prisegta versija.
get ci-formos.parquet https://huggingface.co/datasets/andriusval/blkt-word-frequencies/resolve/18dc052bd8b447cfd80ab3a42d58f6fdac87d0ef/derived/ci-formos.parquet ac415a371a679a3175ba1447c203b2637d6be2e7fb03b171c408a0f2367f4838
S=https://raw.githubusercontent.com/UnicodeMan/hunspell-lt/c562272015f06e2f40c1bf94df64ec411f418e11
get lt_LT.aff $S/lt_LT.aff 49f0aa5e61ace7dbf5005b6e2011d856367992b21a8daec31600fa306d30e28a
get lt_LT.dic $S/lt_LT.dic 56207fe345f813621a522675b707e63263482824b133a68dd6db45a2b62c61c2
# DLKŽ6 Hunspell žodynas: nepakeistas CLARIN-LT failas iš viešos kopijos Hugging Face, prisegta versija.
get DML6_vs_JCL.zip https://huggingface.co/datasets/andriusval/dml6-hunspell/resolve/1ba5e8f0136be6af6e561002ca342fa0428e7587/original/DML6_vs_JCL.zip c31d642a98a8ab49aebed31994615a0ca9fe881d183c9890d3e613cd0708f8fe
if [ -f DML6_vs_JCL.zip ]; then unzip -oq DML6_vs_JCL.zip 'DML6_vs_JCL/lt_LT_DML6.*'; fi
# DLKŽ6 formų lentelė papildo DML6 Hunspell, kuris kai kurių DLKŽ veiksmažodžių asmenuojamų formų nepriima.
# Kitų tekstynų formos (DLKT, MATAS, KLASIUS, LKI publicistika) rodomos stulpelyje „Kiti tekstynai“.
get ci-kiti.parquet https://huggingface.co/datasets/andriusval/lithuanian-corpora-ci-forms/resolve/c408855a86e27e8f8830210ad1057a0659f6d0f7/data/ci-kiti.parquet 6f04ddd819443a8fd1152968ee2cc81a13ef76a18ed23e02bcfe690ec4450064
get ci-knygos.parquet https://huggingface.co/datasets/andriusval/lithuanian-corpora-ci-forms/resolve/a0008365850b97084aedb85180618b5abb6ba0eb/data/ci-knygos.parquet 48f1f9eb49591b5a15c7dd0a76a3f7270e577186477f26bb027f55dacc9b000d
get ci-knygos.meta.json https://huggingface.co/datasets/andriusval/lithuanian-corpora-ci-forms/resolve/a0008365850b97084aedb85180618b5abb6ba0eb/data/ci-knygos.meta.json a5fc601d75b4b02f75689aa6a6f8ab2a2831c33420e6c65c9dfb6944cb3a2cb6
get dlkz-formos.parquet https://huggingface.co/datasets/andriusval/dml6-hunspell/resolve/5b0d70fdd837673a8f5d29f8676290296a0fab3d/derived/dlkz-formos.parquet 45766ae134216cee583d1db3085c181917182e227b2b2bedba12a15a68f04666
# Lemų šaltiniai žymių siūlymui: DLKŽ6 lemos, MATAS ir SIMAS anotacija atskiria lemą nuo homografo.
get dlkz-lemos.parquet https://huggingface.co/datasets/andriusval/dml6-hunspell/resolve/5b0d70fdd837673a8f5d29f8676290296a0fab3d/derived/dlkz-lemos.parquet cde8ce022a841ff10e3fc55c02f191650cd1a3ae115ae6ba7c5f0d05f4836ad0
get matas-anotacija.parquet https://huggingface.co/datasets/andriusval/matas-v3/resolve/e97320428759f326556d453e3f757b50b0b8c988/derived/anotacija.parquet d4eaac705e38a8086631ba21a22274b7d375470ced428b0cbc06b8ea856207ae
get simas-anotacija.parquet https://huggingface.co/datasets/andriusval/simas-word-frequencies/resolve/d294bea719a3c733c72f70a8c62400d9d3cc550f/derived/anotacija.parquet f471d2e882d7fee54b949103fdc90b11212999f1fa93df4cfdf5b845cb2468b3
# VLKK neteiktinų žodžių sąrašas: tik žyma ir REP pasiūlymas, ne atmetimo priežastis.
get neteiktini.parquet https://huggingface.co/datasets/andriusval/vlkk-language-errors/resolve/4f7e86c576240b504e571727dc6bd812e2a261f6/derived/neteiktini.parquet ce496510a733681357f13b500f358fdef1d0b6f1d07f52ed902a9956bca2849c

# Į podėlį dedamas tik pilnas rinkinys, nes to paties rakto podėlio vėliau papildyti negalima.
if [ "$nepavyko" = 0 ] && [ -n "${GITHUB_OUTPUT:-}" ]; then echo "pilni=1" >> "$GITHUB_OUTPUT"; fi
# Be BLKT dažnių ataskaita neturi matų, todėl darbas turi sustoti, o ne pakeisti gerą ataskaitą tuščia.
[ -f ci-formos.parquet ]
