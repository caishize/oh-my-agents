"""Select one batch from a v2 plan. Run at project root. Never execute plan content."""
import argparse
from graphlib import TopologicalSorter
import json
from pathlib import Path
import re


def require(condition, message):
    if not condition:
        raise ValueError(message)


def unique_object(pairs):
    obj = dict(pairs)
    require(len(obj) == len(pairs), "duplicate JSON key")
    return obj


def strings(task, key):
    values = task.get(key, [])
    require(isinstance(values, list) and all(isinstance(s, str) and s.strip() for s in values),
            f"{task['id']}: invalid {key}")
    return values


def has_acceptance(task):
    return isinstance(task.get("acceptance"), str) and bool(task["acceptance"].strip())


def paths(task, key, root):
    for name in strings(task, key):
        path = Path(name)
        require(not path.is_absolute() and ".." not in path.parts
                and not re.search(r"[\\:*?\[\]\x00-\x1f]", name), f"{task['id']}: unsafe {key}")
        resolved = (root / path).resolve()
        require(resolved.is_relative_to(root), f"{task['id']}: {key} outside project")
        yield Path(str(root / path).casefold())  # protect the symlink and its target
        yield Path(str(resolved).casefold())


def conflict(left, right):
    writes, reads = left
    other_writes, other_reads = right
    if not writes or not other_writes:  # unknown write set: serialize
        return True
    return any(a.is_relative_to(b) or b.is_relative_to(a)
               for xs, ys in ((writes, other_writes | other_reads), (reads, other_writes))
               for a in xs for b in ys)


def batch(plan, slots, root=None):
    root = Path(root).resolve(strict=True) if root is not None else Path.cwd()
    require(root.is_dir(), "invalid project root")
    require(slots > 0, "slots must be positive")
    require(isinstance(plan, dict) and plan.get("status") == "active"
            and plan.get("$schema", "execution-plan-v2") == "execution-plan-v2"
            and isinstance(plan.get("tasks"), list) and plan["tasks"], "expected active v2 plan")
    for key in ("id", "feature", "created"):
        require(isinstance(plan.get(key), str) and plan[key].strip(), f"invalid {key}")
    require(re.fullmatch(r"plan-[\w.-]+", plan["id"]), "invalid plan id")

    states, phases, deps, access = {}, {}, {}, {}
    for task in plan["tasks"]:
        require(isinstance(task, dict), "invalid task")
        tid = task.get("id")
        require(isinstance(tid, str) and re.fullmatch(r"task-[\w.-]+", tid)
                and tid not in states, "invalid or duplicate task id")
        states[tid] = task.get("status")
        require(states[tid] in ("pending", "in-progress", "blocked", "done", "skipped"),
                f"{tid}: invalid status")
        require(states[tid] != "done" or has_acceptance(task), f"{tid}: done without acceptance")
        require(isinstance(task.get("title"), str) and task["title"].strip(), f"{tid}: missing title")
        phases[tid] = task.get("phase", 1)
        require(type(phases[tid]) is int and phases[tid] >= 1, f"{tid}: invalid phase")
        deps[tid] = strings(task, "depends_on")
        access[tid] = set(paths(task, "files", root)), set(paths(task, "context_files", root))

    TopologicalSorter(deps).prepare()  # raises CycleError, including self-dependencies
    for tid, parents in deps.items():
        require(all(p in states and phases[p] <= phases[tid] for p in parents),
                f"{tid}: unknown or later-phase dependency")
        if states[tid] in ("in-progress", "done"):
            require(all(states[p] == "done" for p in parents), f"{tid}: unmet dependency")

    active = [t for t in states if states[t] not in ("done", "skipped")]
    phase = min((phases[t] for t in active), default=None)
    resume = [t for t in active if states[t] == "in-progress"]
    require(all(phases[t] == phase for t in resume), "reconcile in-progress tasks across phases")
    ready, reasons = [], {}
    for task in plan["tasks"]:
        tid = task["id"]
        if states[tid] == "blocked":
            reasons[tid] = "blocked"
        elif states[tid] != "pending":
            continue
        elif phases[tid] != phase:
            reasons[tid] = "phase"
        elif any(states[p] != "done" for p in deps[tid]):
            reasons[tid] = "dependency"
        elif not has_acceptance(task):
            reasons[tid] = "acceptance"
        elif len(ready) + len(resume) >= slots:
            reasons[tid] = "capacity"
        elif any(conflict(access[tid], access[t]) for t in resume + ready):
            reasons[tid] = "conflict"
        else:
            ready.append(tid)
    return dict(plan_id=plan["id"], ready=ready, resume=resume, blocked=list(reasons),
                reasons=reasons, complete=not active)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("plan", type=Path)
    parser.add_argument("--slots", type=int, default=1)
    args = parser.parse_args()
    try:
        data = json.loads(args.plan.read_text(encoding="utf-8"), object_pairs_hook=unique_object)
        print(json.dumps(batch(data, args.slots)))
    except (ValueError, OSError, RuntimeError) as error:
        parser.error(str(error))
