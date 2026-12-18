"""Check PoE helper-node definitions across the shader library for clashes.

Parameter names are normalised before comparing. Scans poe_nodes.gdshaderinc, poe_nodes_shared.gdshaderinc and graphs/*.gdshaderinc for
`poe_*` function definitions (graph functions `poeg_*` are ignored) and reports:
  DIFFERS     same POE_NODE_* guard, different bodies in different files (first include wins)
  MULTIGUARD  same function name defined under different guards (redefinition error when both load)
  NOGUARD     function defined in a graph/shared file without any POE_NODE_* guard
  REDEFINED   graph file defines a function that poe_nodes / poe_nodes_shared already define
              (only a WARN when it is the identical body under the same guard: skipped, harmless)
  SIGDIFF     same function name with different signatures in different files
WARN lines: guard name doesn't match POE_NODE_<FUNCNAME_UPPER>, or a guard holds several functions.
Run from tools/poe_lib:  python -I guard_diff.py      (exit code 1 when any error is found)
"""
import glob
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
CORE = ["poe_nodes.gdshaderinc", "poe_nodes_shared.gdshaderinc"]
FUNC_START_RE = re.compile(r"^\s*(?:(?:in|out|inout|highp|mediump|lowp)\s+)*[A-Za-z_]\w*\s+(poe_\w+)\s*\(")
FUNC_RE = re.compile(r"^\s*(?:(?:in|out|inout|highp|mediump|lowp)\s+)*[A-Za-z_]\w*\s+(poe_\w+)\s*\(([^)]*)\)\s*\{")


def strip(s):
    s = re.sub(r"/\*.*?\*/", "", s, flags=re.S)
    s = re.sub(r"//[^\n]*", "", s)
    return re.sub(r"\s+", "", s)


def scan(path):
    """-> list of (func, signature, guard or None, guards stack, body_norm, line)."""
    text = open(path, encoding="utf-8").read().replace("\r\n", "\n")
    lines = text.split("\n")
    stack = []
    out = []
    i = 0
    while i < len(lines):
        ln = lines[i]
        t = ln.strip()
        if t.startswith("#ifndef") or t.startswith("#ifdef") or t.startswith("#if"):
            stack.append(t.split()[1] if len(t.split()) > 1 else "")
        elif t.startswith("#endif"):
            if stack:
                stack.pop()
        else:
            m = FUNC_RE.match(ln)
            if not m and FUNC_START_RE.match(ln) and "{" not in ln:
                # signature split over several lines: join up to the opening brace
                k = i
                joined = ln
                while k + 1 < len(lines) and "{" not in joined and k - i < 12:
                    k += 1
                    joined += " " + lines[k].strip()
                m = FUNC_RE.match(joined)
            if m:
                # collect body by brace matching
                depth = 0
                body = []
                j = i
                while j < len(lines):
                    body.append(lines[j])
                    depth += lines[j].count("{") - lines[j].count("}")
                    if depth <= 0 and "{" in "".join(body):
                        break
                    j += 1
                guard = next((g for g in reversed(stack) if g.startswith("POE_NODE_")), None)
                src = "\n".join(body)
                # rename parameters to positional tokens so `b` vs `base` is not a difference
                names = [re.findall(r"\w+", a)[-1] for a in m.group(2).split(",") if re.findall(r"\w+", a)]
                for k, nm in enumerate(names):
                    src = re.sub(r"\b%s\b" % re.escape(nm), "_arg%d" % k, src)
                sig = strip(src[: src.index("{")])
                out.append((m.group(1), sig, guard, strip(src), i + 1))
                i = j
        i += 1
    return out


def main():
    os.chdir(HERE)
    files = [f for f in CORE if os.path.exists(f)] + sorted(glob.glob("graphs/*.gdshaderinc"))
    defs = {}  # func -> list of (file, sig, guard, body, line)
    guards = {}  # guard -> list of (file, func, body)
    for f in files:
        for func, sig, guard, body, line in scan(f):
            defs.setdefault(func, []).append((f, sig, guard, body, line))
            if guard:
                guards.setdefault(guard, []).append((f, func, body))
    errors = []
    warns = []
    core_funcs = {fn for fn, ds in defs.items() if any(d[0] in CORE for d in ds)}

    for g, items in sorted(guards.items()):
        # group by file: compare the concatenated bodies of each file's guard block
        per_file = {}
        for f, func, body in items:
            per_file.setdefault(f, []).append((func, body))
        variants = {}
        for f, fb in per_file.items():
            variants.setdefault(tuple(fb), []).append(f)
        if len(variants) > 1:
            errors.append("DIFFERS %s: %s" % (g, " | ".join(", ".join(v) for v in variants.values())))
        funcs = sorted({fn for _, fn, _ in items})
        if len(funcs) > 1:
            warns.append("WARN %s holds several functions: %s" % (g, ", ".join(funcs)))
        for fn in funcs:
            want = "POE_NODE_" + fn[4:].upper()
            if g != want and len(funcs) == 1:
                warns.append("WARN %s guards %s (expected %s)" % (g, fn, want))

    for fn, ds in sorted(defs.items()):
        gs = sorted({d[2] or "<none>" for d in ds})
        if len(gs) > 1:
            errors.append("MULTIGUARD %s: %s" % (fn, "; ".join("%s:%d under %s" % (d[0], d[4], d[2]) for d in ds)))
        for d in ds:
            if d[2] is None and d[0] != "poe_nodes.gdshaderinc":
                errors.append("NOGUARD %s: %s:%d" % (fn, d[0], d[4]))
        if fn in core_funcs:
            core_bodies = {d[3] for d in ds if d[0] in CORE}
            core_guards = {d[2] for d in ds if d[0] in CORE}
            for d in ds:
                if d[0] not in CORE:
                    harmless = d[3] in core_bodies and d[2] in core_guards
                    (warns if harmless else errors).append(("WARN " if harmless else "") + "REDEFINED %s: %s:%d (already in %s)" % (
                        fn, d[0], d[4], ", ".join(sorted({x[0] for x in ds if x[0] in CORE}))))
        sigs = {d[1] for d in ds}
        if len(sigs) > 1:
            errors.append("SIGDIFF %s: %s" % (fn, " | ".join("%s:%d %s" % (d[0], d[4], d[1]) for d in ds)))

    for e in errors:
        print(e)
    for w in warns:
        print(w)
    print("files: %d functions: %d guards: %d errors: %d warnings: %d" % (
        len(files), len(defs), len(guards), len(errors), len(warns)))
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
