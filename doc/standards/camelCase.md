# camelCase names and suffixes

- **Standard:** Names and file suffixes are camelCase, first letter lowercase unless grammar needs a capital; headers in file formats are ALL CAPS with spaces.
- **Applies to:** Repos, files, suffixes (.toListen), code identifiers.
- **Function (input → output):** to_listen / ToListen → .toListen; SOURCE_RESPONSE: → SOURCE RESPONSE:
- **Check / run:** `texlua tools/corridor/standards_check.lua "{path}"` → camelCaseSuffix problems
- **Set in:** memory /topics/naming-conventions.md (2026-11-21, 2026-12-01)
