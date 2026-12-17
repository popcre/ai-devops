"""Disposable authorized search. No shared database file or persisted snippets."""
import sqlite3


def lookup(entries, words):
    db = sqlite3.connect(":memory:")
    try:
        db.execute("CREATE VIRTUAL TABLE kb USING fts5(id UNINDEXED, terms, tokenize='unicode61 remove_diacritics 0')")
        db.executemany("INSERT INTO kb VALUES (?,?)", [(k, " ".join(sorted(v))) for k, v in entries.items()])
        hits = set()
        for word in words:
            hits.update(k for k, in db.execute("SELECT id FROM kb WHERE kb MATCH ?", ('"' + word + '"',)))
        return hits
    finally:
        db.close()
