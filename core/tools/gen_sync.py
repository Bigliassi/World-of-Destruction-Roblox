#!/usr/bin/env python3
"""Generate a Luau script that writes every file under Roblox/core/src into the open Studio place.

Mapping: src/<Service>/<Folder...>/<Name>.<kind>.luau
  .server.luau -> Script, .client.luau -> LocalScript, .luau -> ModuleScript
Existing instances are updated in place (ScriptEditorService), missing folders are created.
"""
import os, sys

ROOT = os.path.join(os.path.dirname(__file__), "..", "src")

def long_str(s):
    eq = "=" * 4
    while f"]{eq}]" in s:
        eq += "="
    return f"[{eq}[{s}]{eq}]"

entries = []
for dirpath, _, files in os.walk(ROOT):
    for f in sorted(files):
        if not f.endswith(".luau"):
            continue
        full = os.path.join(dirpath, f)
        rel = os.path.relpath(full, ROOT).replace(os.sep, "/")
        parts = rel.split("/")
        name = parts[-1]
        if name.endswith(".server.luau"):
            cls, base = "Script", name[:-len(".server.luau")]
        elif name.endswith(".client.luau"):
            cls, base = "LocalScript", name[:-len(".client.luau")]
        else:
            cls, base = "ModuleScript", name[:-len(".luau")]
        src = open(full, encoding="utf-8").read()
        entries.append((parts[0], parts[1:-1], base, cls, src))

only = set(sys.argv[1:])
out = ['local SES = game:GetService("ScriptEditorService")', "local results = {}"]
out.append('''local function ensureContainer(parent, name)
\tlocal c = parent:FindFirstChild(name)
\tif not c then c = Instance.new("Folder"); c.Name = name; c.Parent = parent end
\treturn c
end
local function ensure(parent, name, cls)
\tlocal c = parent:FindFirstChild(name)
\tif c and not c:IsA(cls) then c:Destroy(); c = nil end
\tif not c then c = Instance.new(cls); c.Name = name; c.Parent = parent end
\treturn c
end''')
for svc, folders, base, cls, src in entries:
    if only and base not in only:
        continue
    out.append("do")
    p_expr = f'game:GetService("{svc}")'
    out.append(f"\tlocal p = {p_expr}")
    for fo in folders:
        out.append(f'\tp = ensureContainer(p, "{fo}")')
    out.append(f'\tlocal s = ensure(p, "{base}", "{cls}")')
    out.append(f'\tlocal src = {long_str(src)}')
    out.append('\tSES:UpdateSourceAsync(s, function() return src end)')
    out.append(f'\ttable.insert(results, s:GetFullName() .. " (" .. #src .. ")")')
    out.append("end")
out.append('return table.concat(results, "\\n")')
print("\n".join(out))
