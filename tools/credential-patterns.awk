# Print config/credential-patterns.tsv as one extended regular expression.
# A missing, empty or malformed file exits non-zero and prints nothing, so a
# caller can never search with a weaker list than the file holds (#3981).
BEGIN { FS = "\t" }
{ sub(/\r$/, "") }
/^[ \t]*(#|$)/ { next }
NF != 2 || $1 == "" || $2 == "" { bad = 1; exit }
{ joined = joined separator "(" $2 ")"; separator = "|" }
END { if (bad || joined == "") exit 1; print joined }
