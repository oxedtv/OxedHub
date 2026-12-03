# Builds Modules/OxedModules/DungeonGuide/ForeverLoot.lua from the Forever
# section of the loot data file (Forever's own dungeons only).
# Usage: python scripts/gen-forever-loot.py <data.lua> Modules/OxedModules/DungeonGuide/ForeverLoot.lua

import io, re, sys

src, dst = sys.argv[1], sys.argv[2]
text = io.open(src, encoding="utf-8-sig").read()
start = text.index("-- New Custom Dungeons")
text = text[start:]
m = re.search(r"^(local |watcher|pulseEngine)", text, re.M)
if m: text = text[:m.start()]

# Tokenizer for the small subset of Lua these tables use.
TOK = re.compile(r'''
    (?P<ws>\s+) | (?P<comment>--[^\n]*) |
    (?P<str>"(?:\\.|[^"\\])*") | (?P<num>\d+(?:\.\d+)?) |
    (?P<id>[A-Za-z_][A-Za-z0-9_]*) | (?P<op>\.\.|[{}\[\]=,;()])
''', re.X)

def tokens(s):
    pos = 0
    out = []
    while pos < len(s):
        m = TOK.match(s, pos)
        if not m:
            raise SystemExit("cannot read at %d: %r" % (pos, s[pos:pos+40]))
        pos = m.end()
        k = m.lastgroup
        if k in ("ws", "comment"):
            continue
        out.append((k, m.group(k)))
    return out

class P:
    def __init__(self, toks): self.t, self.i = toks, 0
    def peek(self, o=0): return self.t[self.i + o] if self.i + o < len(self.t) else (None, None)
    def take(self, v=None):
        tok = self.t[self.i]; self.i += 1
        if v is not None and tok[1] != v: raise SystemExit("expected %s got %r" % (v, tok))
        return tok
    def value(self):
        k, v = self.peek()
        if v == "{": return self.table()
        parts = [self.atom()]
        while self.peek()[1] == "..":
            self.take(); parts.append(self.atom())
        if len(parts) == 1: return parts[0]
        return "".join(p for p in parts if isinstance(p, str) and not p.startswith("$"))
    def atom(self):
        k, v = self.take()
        if k == "str": return bytes(v[1:-1], "utf-8").decode("unicode_escape").encode("latin-1").decode("utf-8")
        if k == "num": return float(v) if "." in v else int(v)
        if k == "id":
            if v == "true": return True
            if v == "false": return False
            if v == "nil": return None
            if self.peek()[1] == "[":   # AL["Trash"]: the English text itself
                self.take("["); inner = self.value(); self.take("]")
                return inner
            return "$" + v          # a constant (NORMAL_DIFF, LTNX, ...)
        raise SystemExit("unexpected %r" % ((k, v),))
    def table(self):
        self.take("{")
        arr, rec = [], {}
        while self.peek()[1] != "}":
            k, v = self.peek()
            if v == "[":
                self.take(); key = self.value(); self.take("]"); self.take("="); rec[key] = self.value()
            elif k == "id" and self.peek(1)[1] == "=":
                self.take(); self.take("="); rec[v] = self.value()
            else:
                arr.append(self.value())
            if self.peek()[1] in (",", ";"): self.take()
        self.take("}")
        return {"arr": arr, "rec": rec}

toks = tokens(text)
p = P(toks)
contents = []
while p.i < len(toks):
    if p.peek()[1] == "data" and p.peek(1)[1] == "[":
        p.take(); p.take("["); cid = p.value(); p.take("]"); p.take("=")
        contents.append((cid, p.table()))
    else:
        p.i += 1

def lua(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'

out = []
out.append("-- ============================================================================")
out.append("-- Dungeon Guide: the bosses and loot of Forever's own dungeons and raids,")
out.append("-- for players without a loot addon. Generated; never edit by hand.")
out.append("-- ============================================================================")
out.append("")
out.append("local _, OxedHub = ...")
out.append("")
out.append("OxedHub.DungeonGuideForever = {")
nb = ni = 0
for cid, t in contents:
    rec = t["rec"]
    name = rec.get("name")
    if not isinstance(name, str) or not name.strip():
        continue
    name = name.strip()
    raid = rec.get("ContentType") == "$FOREVER_RAID_CONTENT"
    lr = rec.get("LevelRange")
    lo = hi = None
    if isinstance(lr, dict) and len(lr["arr"]) >= 3:
        lo, hi = lr["arr"][1], lr["arr"][2]
    head = "    { id = %s, name = %s, raid = %s" % (lua(cid), lua(name), "true" if raid else "false")
    if lo is not None: head += ", min = %d, max = %d" % (lo, hi)
    out.append(head + ",")
    out.append("      bosses = {")
    for boss in rec["items"]["arr"]:
        br = boss["rec"]
        bname = br.get("name")
        if not isinstance(bname, str):
            bname = "Trash" if br.get("ExtraList") else None
        if not bname:
            continue
        rows = br.get("$NORMAL_DIFF", {"arr": []})["arr"]
        ids = []
        for row in rows:
            a = row["arr"]
            if len(a) >= 2 and isinstance(a[1], int) and a[1] > 0 and a[1] not in ids:
                ids.append(a[1])
        extra = ""
        if br.get("specialType") == "rare": extra += ", rare = true"
        if br.get("ExtraList"): extra += ", trash = true"
        out.append("        { name = %s%s, items = { %s } }," % (lua(bname.strip()), extra, ", ".join(str(i) for i in ids)))
        nb += 1; ni += len(ids)
    out.append("      },")
    out.append("    },")
out.append("}")
io.open(dst, "w", encoding="utf-8", newline="\n").write("\n".join(out) + "\n")
print("contents", len(contents), "bosses", nb, "items", ni)
