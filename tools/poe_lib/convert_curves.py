"""Rewrite PCURVE curve params in a graph batch file to native CurveTexture samplers.

Only names declared `@param <name> curve ...` are touched: `vec4 <name>[10]` -> `sampler2D <name>`,
`PCURVE(` -> `poe_curvetex(`, `PLOOKUP(` -> `PLOOKUP_T(`. Idempotent. Usage: python -I convert_curves.py <file>...
"""
import re, sys
for path in sys.argv[1:]:
    s = open(path, encoding="utf-8").read()
    names = set(re.findall(r"//\s*@param\s+(\w+)\s+curve\b", s))
    n0 = s
    for n in names:
        s = re.sub(r"\bvec4\s+%s\s*\[\s*10\s*\]" % re.escape(n), "sampler2D " + n, s)
    s = re.sub(r"\bPCURVE\(", "poe_curvetex(", s)
    s = re.sub(r"\bPLOOKUP\(", "PLOOKUP_T(", s)
    left = re.findall(r"\bvec4\s+\w+\s*\[\s*10\s*\]", s)
    open(path, "w", encoding="utf-8").write(s)
    print(f"{path}: {len(names)} curve params, changed={s != n0}, leftover vec4[10]={left}")
