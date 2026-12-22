"""Ask one plain question for every settled entry and prove the startup note shows that entry.

`list` prints every settled entry so a separate writer can phrase the questions.
`score` refuses an incomplete question set, so 100% always means every entry.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
from functools import lru_cache
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from tools.repo_knowledge import context, hybrid_index


def governing(root, repo):
    """Registered entries, plus current decision files that hold none."""
    rows = context.official(root, repo)
    return rows + context.decision_documents(root, repo, context.official_head(root, repo)[0], rows)


def entries(roots):
    return [{"repo": repo, "id": row["id"], "source": row["source"], "title": row["title"],
             "includes": row["includes"], "label": context.entry_label(row)}
            for repo, root in roots.items() for row in governing(Path(root), repo)
            if row["status"] == "settled"]


def shown(result, entry):
    """The entry itself, or the exact section that holds it, is among the pointers."""
    if any(row["id"] == entry["id"] for row in result.get("decisions", [])):
        return True
    return any(f"{hit['rel_path']}#{hit['anchor']}" == entry["source"] and hit["repo"] == entry["repo"]
               for hit in result.get("hits", []))


def callers(repo, roots):
    """Company entries must also reach every application that depends on them."""
    return [repo] + ([key for key in roots if context.needs_company(key)] if repo == "shared-db" else [])


def score(roots, questions, jobs=6, startup=context.startup_message, part=(0, 1)):
    rows = entries(roots)
    missing = [row["id"] for row in rows if not questions.get(row["id"], "").strip()]
    if missing:
        raise SystemExit("no question for: " + ", ".join(missing))

    def ask(item):
        row, caller = item
        text, result = startup(Path(roots[caller]), questions[row["id"]])
        ranked = shown(result, row)
        listed = text.partition("\nEvery settled entry and decision")[2]
        return {"id": row["id"], "caller": caller, "mode": result.get("mode"), "ranked": ranked,
                "shown": row["label"] in listed, "size": len(text)}

    work = [(row, caller) for row in rows for caller in callers(row["repo"], roots)][part[0]::part[1]]
    with ThreadPoolExecutor(jobs) as pool:
        return list(pool.map(ask, work))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["list", "score"])
    parser.add_argument("--roots", type=Path, required=True, help="JSON map of repository key to checkout")
    parser.add_argument("--questions", type=Path, help="JSON map of entry id to question")
    parser.add_argument("--jobs", type=int, default=2)
    parser.add_argument("--part", default="0/1", help="INDEX/COUNT, to split the work across processes")
    args = parser.parse_args()
    roots = json.loads(args.roots.read_text(encoding="utf-8"))
    # One run measures one official revision: check access and load the model once, not per question.
    context.official_head = lru_cache(maxsize=None)(context.official_head)
    hybrid_index.load_offline_embedder = lru_cache(maxsize=None)(hybrid_index.load_offline_embedder)
    if args.action == "list":
        print(json.dumps(entries(roots), indent=1))
        return 0
    results = score(roots, json.loads(args.questions.read_text(encoding="utf-8")), args.jobs,
                    part=tuple(int(n) for n in args.part.split("/")))
    for row in results:
        if not row["shown"] or row["mode"] != "hybrid":
            print(json.dumps(row))
    good = sum(row["shown"] for row in results)
    print(f"largest note {max(row['size'] for row in results)} characters; "
          f"{sum(row['ranked'] for row in results)} ranked it near the top")
    print(f"{good} of {len(results)} lookups showed the entry; "
          f"{len({row['id'] for row in results})} entries, {len({row['id'] for row in results if not row['shown']})} missed")
    return 0 if good == len(results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
