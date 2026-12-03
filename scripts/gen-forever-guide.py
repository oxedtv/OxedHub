# Builds Modules/OxedModules/DungeonGuide/ForeverGuide.lua: every dungeon's
# bosses, their loot and drop chances, their abilities and tactics, plus each
# dungeon's tips, entrance directions and dangerous trash.
# Usage: python -I scripts/gen-forever-guide.py <source addon folder> Modules/OxedModules/DungeonGuide/ForeverGuide.lua

import io, os, re, sys

# ── A small reader for the Lua tables in those files ────────────────────────

TOKEN = re.compile(r'''
    (?P<ws>\s+|--\[\[.*?\]\]|--[^\n]*)
  | (?P<str>"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')
  | (?P<num>-?\d+(?:\.\d+)?)
  | (?P<name>[A-Za-z_][A-Za-z_0-9]*)
  | (?P<sym>[{}\[\]=,;])
''', re.S | re.X)

def tokens(text, pos):
    while pos < len(text):
        m = TOKEN.match(text, pos)
        if not m:
            raise ValueError("cannot read at %d: %r" % (pos, text[pos:pos + 40]))
        pos = m.end()
        kind = m.lastgroup
        if kind != "ws":
            yield kind, m.group(kind)

def unquote(s):
    body = s[1:-1]
    return re.sub(r'\\(.)', lambda m: {"n": "\n", "t": "\t"}.get(m.group(1), m.group(1)), body)

class Reader:
    def __init__(self, toks): self.t, self.i = toks, 0
    def next(self):
        tok = self.t[self.i]; self.i += 1; return tok
    def peek(self, n=0): return self.t[self.i + n]

    def value(self):
        kind, v = self.next()
        if kind == "str": return unquote(v)
        if kind == "num": return float(v) if "." in v else int(v)
        if kind == "name": return {"true": True, "false": False, "nil": None}.get(v, v)
        if v == "{": return self.table()
        raise ValueError("unexpected %r" % v)

    def table(self):
        arr, d = [], {}
        while True:
            kind, v = self.peek()
            if v == "}": self.next(); break
            if v in (",", ";"): self.next(); continue
            if v == "[":
                self.next(); key = self.value(); self.next(); self.next()
                d[key] = self.value(); continue
            if kind == "name" and self.peek(1)[1] == "=":
                self.next(); self.next(); d[v] = self.value(); continue
            arr.append(self.value())
        if d and arr:
            for i, x in enumerate(arr): d[i + 1] = x
            return d
        return d if d else arr

def read(path, field):
    text = io.open(path, encoding="utf-8").read()
    m = re.search(r'ns\.%s\s*=\s*\{' % field, text)
    if not m:
        raise SystemExit("%s not found in %s" % (field, path))
    return Reader(list(tokens(text, m.end()))).table()

# ── Text clean-up ───────────────────────────────────────────────────────────

CJK = re.compile(r'[\u3000-\u9fff\uff00-\uffef]')

def english(s):
    return isinstance(s, str) and s.strip() != "" and not CJK.search(s)

def lua_str(s):
    s = s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("|", "||")
    return '"' + s + '"'

# ── Build ───────────────────────────────────────────────────────────────────

RAIDS = {"onyxias_lair", "molten_core", "blackwing_lair", "zul_gurub", "naxxramas",
         "ruins_of_ahnqiraj", "temple_of_ahnqiraj"}

# Names as the game and the rest of the guide spell them.
RENAME = {"onyxias_lair": "Onyxia's Lair", "sunken_temple": "Temple of Atal'Hakkar"}
LEVELS = {"onyxias_lair": (60, 60)}

def main(src, out):
    data = os.path.join(src, "Core", "Data")
    meta = read(os.path.join(data, "enUS", "Data_Dungeons.lua"), "DungeonData")
    loot = read(os.path.join(data, "enUS", "Data_DungeonLoot.lua"), "DungeonLoot")
    guide = read(os.path.join(data, "enUS", "Data_DungeonGuide.lua"), "DungeonGuide")
    skills = read(os.path.join(data, "Data_BossSkills.lua"), "BossSkills")

    order = [d["id"] for d in meta.get("dungeons", [])]
    byId = {d["id"]: d for d in meta.get("dungeons", [])}
    for k in loot:
        if k not in byId: order.append(k)

    lines = [
        "-- ============================================================================",
        "-- Dungeon Guide: bosses, loot, abilities and tactics of every Forever dungeon,",
        "-- with tips and entrance directions. Generated; never edit by hand.",
        "-- ============================================================================",
        "",
        "local _, OxedHub = ...",
        "",
        "OxedHub.DungeonGuideBook = {",
    ]
    for did in order:
        d = byId.get(did, {})
        g = guide.get(did, {}) if isinstance(guide, dict) else {}
        name = d.get("nameEn") or did.replace("_", " ").title()
        local = d.get("name") or ""
        # Wings of one dungeon read "Scarlet Monastery - Graveyard".
        if not d.get("isNew") and ": " in local:
            name = local.replace(": ", " - ")
        name = RENAME.get(did, name)
        raid = did in RAIDS
        if not loot.get(did):
            continue
        lines.append("  { id = %s, name = %s, raid = %s, new = %s, min = %s, max = %s," % (
            lua_str(did), lua_str(name), "true" if raid else "false",
            "true" if d.get("isNew") else "false",
            d.get("levelMin") or LEVELS.get(did, ("nil",))[0], d.get("levelMax") or LEVELS.get(did, ("nil", "nil"))[1]))
        tips = [t for t in (g.get("tips") or []) if english(t)]
        if tips:
            lines.append("    tips = {")
            for t in tips: lines.append("      %s," % lua_str(t))
            lines.append("    },")
        ent = g.get("entrance") or {}
        for side in ("H", "A"):
            v = ent.get(side)
            if isinstance(v, str): v = [v]
            v = [x for x in (v or []) if english(x)]
            if v:
                lines.append("    entrance%s = { %s }," % (side, ", ".join(lua_str(x) for x in v)))
        trash = [t for t in (g.get("trash") or []) if isinstance(t, dict) and english(t.get("text"))]
        if trash:
            lines.append("    trash = {")
            for t in trash:
                lines.append("      { title = %s, text = %s }," % (
                    lua_str(t.get("title") if english(t.get("title")) else ""), lua_str(t["text"])))
            lines.append("    },")
        tactics = {}
        for b in (g.get("bosses") or []):
            if isinstance(b, dict) and english(b.get("text")) and b.get("en"):
                tactics[b["en"]] = b["text"]
        sk = skills.get(did, {}) if isinstance(skills, dict) else {}
        lines.append("    bosses = {")
        for row in loot.get(did, []):
            bname = row[0]
            level = row[2] if len(row) > 2 and english(row[2]) else ""
            level = re.sub(r'^Lv\s*', "", level)
            npc = row[3] if len(row) > 3 else ""
            items, chances = [], []
            for it in (row[4] if len(row) > 4 else []):
                if isinstance(it, list) and it and isinstance(it[0], int):
                    if it[0] not in items:
                        items.append(it[0])
                        if len(it) > 1 and isinstance(it[1], (int, float)):
                            chances.append("[%d] = %s" % (it[0], it[1]))
            parts = ["name = %s" % lua_str(bname)]
            if level: parts.append("level = %s" % lua_str(level))
            if isinstance(npc, str) and npc.isdigit(): parts.append("npc = %s" % npc)
            parts.append("items = { %s }" % ", ".join(str(i) for i in items))
            if chances: parts.append("chance = { %s }" % ", ".join(chances))
            spells = [s[2] for s in (sk.get(bname) or []) if isinstance(s, list) and len(s) > 2 and isinstance(s[2], int)]
            if spells: parts.append("spells = { %s }" % ", ".join(str(s) for s in spells))
            if bname in tactics: parts.append("tactic = %s" % lua_str(tactics[bname]))
            lines.append("      { %s }," % ", ".join(parts))
        lines.append("    },")
        lines.append("  },")
    lines.append("}")
    lines.append("")
    io.open(out, "w", encoding="utf-8", newline="\n").write("\n".join(lines))
    print("wrote %s" % out)

if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
