import collections
import json
from pathlib import Path
import subprocess
import sys
import tomllib


workspace = Path(__file__).resolve().parent.parent
explicit_roots = bool(sys.argv[1:])
roots = (
    [Path(arg).resolve() for arg in sys.argv[1:]]
    if explicit_roots
    else [workspace / '.agents/skills', Path.home() / '.agents/skills']
)
disabled = set()
errors = []
warnings = []
if not explicit_roots:
    for config in [Path.home() / '.codex/config.toml', workspace / '.codex/config.toml']:
        if not config.exists():
            continue
        try:
            settings = tomllib.loads(config.read_text())
            for skill in settings.get('skills', {}).get('config', []):
                path = Path(skill['path']).expanduser()
                if not path.is_absolute():
                    path = config.parent / path
                path = path.resolve()
                if skill.get('enabled', True):
                    disabled.discard(path)
                else:
                    disabled.add(path)
        except (ValueError, KeyError, TypeError) as error:
            errors.append(f'{config}: invalid skill configuration: {error}')

skills = collections.defaultdict(list)
seen = set()
count = 0
inactive = 0
catalog_chars = 0
for root in roots:
    if explicit_roots and not root.is_dir():
        errors.append(f'{root}: skill root does not exist')
    for entry in sorted(root.glob('*/SKILL.md')):
        resolved = entry.resolve()
        if resolved in seen:
            continue
        seen.add(resolved)
        count += 1
        try:
            lines = entry.read_text().splitlines()
            if not lines or lines[0] != '---':
                raise ValueError('missing YAML frontmatter')
            end = lines.index('---', 1)
            result = subprocess.run(
                ['yq', '-o=json', '.'],
                input='\n'.join(lines[1:end]),
                capture_output=True,
                text=True,
            )
            if result.returncode:
                raise ValueError('invalid YAML frontmatter')
            metadata = json.loads(result.stdout)
            if not isinstance(metadata, dict):
                raise ValueError('frontmatter must be a mapping')
            for key in ['name', 'description']:
                if not isinstance(metadata.get(key), str) or not metadata[key].strip():
                    raise ValueError(f'{key} must be a nonempty string')
        except (ValueError, OSError) as error:
            errors.append(f'{entry}: {error}')
            continue
        if resolved in disabled or entry.parent.resolve() in disabled:
            inactive += 1
            continue
        name = metadata['name']
        description = metadata['description']
        skills[name].append(entry)
        catalog_chars += len(f'- {name}: {description} (file: {entry})\n')
        if description.strip().lower() == '(no description)':
            warnings.append(f'{entry}: replace placeholder description')

for name, entries in skills.items():
    if len(entries) > 1:
        warnings.append(f'duplicate active skill {name}: ' + ', '.join(map(str, entries)))

print(f'  {count} skill entrypoints checked; {inactive} disabled in Codex')
print(f'  Workspace/global catalog: {sum(map(len, skills.values()))} active entries, {catalog_chars:,} characters before host truncation')
print('  Plugin and system skills are additional; inspect the Codex skill list for the complete catalog.')
for warning in warnings:
    print(f'  Warning: {warning}')
for error in errors:
    print(f'  Error: {error}')
sys.exit(1 if errors else 0)
