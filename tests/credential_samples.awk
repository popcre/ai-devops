# Expand tests/credential-samples.tsv to kind<TAB>sample at run time.
BEGIN { FS = "\t" }
{ sub(/\r$/, "") }
/^[ \t]*(#|$)/ { next }
{
  count = split($2, part, "+"); sample = ""
  for (i = 1; i <= count; i++) {
    times = 1; text = part[i]
    if (match(text, /\*[0-9]+$/)) { times = substr(text, RSTART + 1) + 0; text = substr(text, 1, RSTART - 1) }
    while (times-- > 0) sample = sample text
  }
  print $1 "\t" sample
}
