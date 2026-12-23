#!/bin/bash
# Downloads real foam-blaster, impact and voice recordings from Freesound to the T7.
# Every ID was listed under Freesound's CC0 (public domain) filter. Each page is checked again here:
# a recording whose page doesn't say CC0 is moved to rejected/ and never used.
set -u
D="${DARTS_T7:-/Volumes/DartsT7}/assets/sfx/raw"; mkdir -p "$D/rejected"; cd "$D" || exit 1
for i in 108438_1587243 516638_9761028 654193_11113442 188966_71257 125389_1819657 863460_15176424 372589_2402876 372590_2402876 \
  108442_1587243 516757_7117640 553906_12361046 535754_2061858 863448_15176424 592033_3727678 707218_2397507 609577_13355471 642704_126750 \
  186922_545448 769904_16350347 629977_12715066 641234_13383190 339620_2020675 708651_14711759 333516_5117035 626325_13858308 816469_17591527 \
  222501_71257 477823_10215619 474557_3036029 628183_5088476 339162_5938465 508389_9204222 547344_10485775 743351_71257 686365_14887702 \
  163441_2943714 560556_2019171 725410_15728439 438912_8988572 719053_1038806 47356_428447 528732_10881859 493743_9500139 818199_5287430 \
  267882_3647006 543176_9915489 432912_7949600 709048_12187251 421135_5820033 151235_140737 390760_7350412 563529_12649120; do
  a=${i%%_*}
  curl -sSf --max-time 90 -o "$a.mp3" "https://cdn.freesound.org/previews/${a%???}/$i-hq.mp3" || { echo "$a: download failed"; continue; }
  page=$(curl -sSL --max-time 30 "https://freesound.org/s/$a/")
  if grep -q "publicdomain/zero" <<<"$page"; then echo "$a CC0 $(sed -n 's:.*<title>\([^<]*\).*:\1:p' <<<"$page" | head -1)" | tee -a sources.txt
  else echo "$a: not confirmed CC0, set aside"; mv "$a.mp3" rejected/; fi
  sleep 0.3
done
echo "Done: $(ls ./*.mp3 | wc -l) recordings in $D"
