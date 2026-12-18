#!/usr/bin/env python3
"""Static package checks. Useful before installation, not a live Claude or Godot test."""
# Installed 11 Nov 2026: package-only files (README_FIRST, audit log, cowork/) live under docs/ai-team/package/.
from pathlib import Path
import re, sys

root = Path(__file__).resolve().parent.parent
core_rulebooks = [
    'docs/ai-team/CONSTITUTION.md', 'docs/ai-team/WORKFLOW.md',
    'docs/ai-team/TEST_GATES.md', 'docs/PONYTAIL_RULES.md',
]
required = core_rulebooks + [
    'CLAUDE.md', 'README.md', 'docs/DOC_MAP.md',
    'docs/ai-team/package/cowork/PROJECT_INSTRUCTIONS.txt', 'docs/ai-team/package/cowork/COORDINATOR_BOOTSTRAP.md',
    'docs/ai-team/TASK_BRIEF_TEMPLATE.md', 'docs/ai-team/HANDOFF_TEMPLATE.md',
]
errors=[]
for rel in required:
    if not (root/rel).is_file(): errors.append(f'MISSING: {rel}')
if errors:
    for e in errors: print(e)
    sys.exit(1)
agent_files = sorted((root/'.claude/agents').glob('*.md'))
skill_files = sorted((root/'.claude/skills').glob('*/SKILL.md'))
if len(agent_files) != 9: errors.append(f'EXPECTED 9 agent definitions, got {len(agent_files)}')
if len(skill_files) != 12: errors.append(f'EXPECTED 12 skill definitions, got {len(skill_files)}')

def frontmatter(path):
    raw=path.read_text(encoding='utf-8')
    m=re.match(r'\A---\n(.*?)\n---\n',raw,re.S)
    if not m:
        errors.append(f'MISSING/BROKEN FRONTMATTER: {path.relative_to(root)}'); return {}
    vals={}
    for line in m.group(1).splitlines():
        if ':' in line:
            k,v=line.split(':',1)
            vals[k.strip()]=v.strip()
    return vals

for path in agent_files+skill_files:
    data=frontmatter(path)
    for key in ('name','description'):
        if not data.get(key): errors.append(f'MISSING {key}: {path.relative_to(root)}')
    if path.name=='SKILL.md' and data.get('name')!=path.parent.name:
        errors.append(f'SKILL NAME/DIR MISMATCH: {path}')
    if path.name!='SKILL.md':
        if data.get('model') not in {'sonnet','opus','haiku','fable','inherit'}:
            errors.append(f'UNKNOWN MODEL ALIAS: {path}')
        if data.get('effort') not in {'low','medium','high','xhigh','max'}:
            errors.append(f'UNKNOWN EFFORT: {path}')
for name in ('gate-reviewer','art-reviewer'):
    p=root/f'.claude/agents/{name}.md'; d=frontmatter(p)
    allowed=set(v.strip() for v in d.get('tools','').split(','))
    if allowed!={'Read','Grep','Glob'}: errors.append(f'REVIEWER MUST BE READ ONLY: {name}')

for path in (root/'docs/ai-team').glob('*.md'):
    s=path.read_text(encoding='utf-8')
    if 'Status:' not in s and path.name not in {'SOURCES_AND_ASSUMPTIONS.md','EVALUATION_CASES.md'}:
        errors.append(f'NO STATUS: {path.name}')

policy = '\n'.join((root/p).read_text(encoding='utf-8') for p in core_rulebooks if (root/p).is_file())
for term in ('dev', 'main', 'PROPOSED', 'SOURCE UNVERIFIED',
             'SYNC PENDING', 'NOT RUN', 'water record', 'Foundation', 'Ceiling'):
    if term.lower() not in policy.lower(): errors.append(f'MISSING POLICY TERM: {term}')

# Key behavior is routed in all entry points; these assertions are not agent evaluations.
entrypoints = {
    'CLAUDE.md': ('CONSTITUTION.md','WORKFLOW.md','TEST_GATES.md','PONYTAIL_RULES.md','docs/DOC_MAP.md'),
    'README.md': ('CLAUDE.md','docs/DOC_MAP.md','WORKFLOW.md'),
    'docs/ai-team/package/cowork/PROJECT_INSTRUCTIONS.txt': ('CLAUDE.md','CONSTITUTION.md','WORKFLOW.md','TEST_GATES.md','PONYTAIL_RULES.md','Coordinator'),
    'docs/ai-team/package/cowork/COORDINATOR_BOOTSTRAP.md': ('CLAUDE.md','CONSTITUTION.md','WORKFLOW.md','TEST_GATES.md','PONYTAIL_RULES.md'),
}
for rel,terms in entrypoints.items():
    if not (root/rel).is_file(): continue  # already reported MISSING
    s=(root/rel).read_text(encoding='utf-8').lower()
    for term in terms:
        if term.lower() not in s: errors.append(f'MISSING ENTRYPOINT POINTER {term}: {rel}')

# Live readers must not route back to retired rulebooks. Historical evidence may cite them.
retired = ('DECISION_AUTHORITY.md','DOCUMENT_AUTHORITY.md','ROLE_CATALOG.md',
           'SESSION_LIFECYCLE.md','START_HERE.md','RULES.md')
active = set(required) | {'docs/ai-team/EVALUATION_CASES.md', 'docs/ai-team/COORDINATOR_STATE_TEMPLATE.md'} | {str(p.relative_to(root)) for p in agent_files + skill_files}
for rel in active:
    path=root/rel
    if not path.is_file(): continue
    s=path.read_text(encoding='utf-8')
    for name in retired:
        # RULES.md must not match PONYTAIL_RULES.md; reject both short and qualified paths.
        if re.search(r'(?<![\w])'+re.escape(name)+r'\b',s):
            errors.append(f'RETIRED RULEBOOK IN ACTIVE ROUTING: {rel}: {name}')

# Redirects are optional temporary compatibility files, never required forever.
for rel in ('RULES.md','docs/START_HERE.md',*(f'docs/ai-team/{n}' for n in retired[:4])):
    path=root/rel
    if path.is_file() and ('RETIRED AS AUTHORITY' not in path.read_text() or len(path.read_text().splitlines())>8):
        errors.append(f'RETIRED RULEBOOK REVIVED: {rel}')

# Tests are not allowed to silently become claims about what ran.
for rel in ('docs/ai-team/TEST_GATES.md','docs/ai-team/WORKFLOW.md',
            '.claude/skills/nightly-dev-checkpoint/SKILL.md'):
    s=(root/rel).read_text(encoding='utf-8').lower()
    if 'sha' not in s: errors.append(f'NO EXACT SHA CONCEPT: {rel}')
for rel in ('CLAUDE.md', 'docs/ai-team/WORKFLOW.md','docs/ai-team/package/cowork/PROJECT_INSTRUCTIONS.txt'):
    s=(root/rel).read_text(encoding='utf-8').lower()
    if 'there is no daily branch' in s or 'dailydev_yyyy' in s:
        errors.append(f'SUPERSEDED OLD RULE IN ACTIVE ENTRY: {rel}')

# Cowork upload copies must match the repo skills byte for byte (one master: the repo SKILL.md).
import zipfile
for path in skill_files:
    z=root/f'docs/ai-team/package/cowork/skill_uploads/{path.parent.name}.zip'
    try:
        same=zipfile.ZipFile(z).read(f'{path.parent.name}/skill.md')==path.read_bytes()
    except (OSError, KeyError, zipfile.BadZipFile):
        same=False
    if not same: errors.append(f'COWORK SKILL ZIP MISSING OR STALE: {z.name}')

# Ponytail v5.3.3 (docs/ai-team/PONYTAIL_INSTALL.md): one master text, ranked below the constitution,
# vendored skills pinned to the reviewed upstream commit, and no third-party hooks or plugins enabled
# in the shared settings without a reviewed change to this check.
PONYTAIL_COMMIT='7801d061243d7b753bad0e0b3c057cd250b11755'
rules=(root/'docs/PONYTAIL_RULES.md').read_text(encoding='utf-8')
for term in (PONYTAIL_COMMIT,'CONSTITUTION.md','TEST_GATES.md','never overrides','NOT RUN'):
    if term not in rules: errors.append(f'PONYTAIL_RULES MISSING: {term}')
if not (root/'docs/ai-team/PONYTAIL_INSTALL.md').is_file(): errors.append('MISSING: docs/ai-team/PONYTAIL_INSTALL.md')
for name in ('ponytail-review','ponytail-audit','ponytail-debt'):
    p=root/f'.claude/skills/{name}/SKILL.md'
    t=p.read_text(encoding='utf-8') if p.is_file() else ''
    for term in (PONYTAIL_COMMIT[:8],'PONYTAIL_RULES.md'):
        if term not in t: errors.append(f'PONYTAIL SKILL {name} MISSING: {term}')
# Meshy skill (docs/assets/MESHY_INSTALL.md): vendored release pinned, Dynasty note on top, no scripts beside the text.
MESHY_SKILL_VERSION='0.9.8'
for mname in ('meshy-3d-generation','meshy-3d-printing'):
    mt=(root/f'.claude/skills/{mname}/SKILL.md').read_text(encoding='utf-8') if (root/f'.claude/skills/{mname}/SKILL.md').is_file() else ''
    for term in ('Dynasty note','MESHY_LEDGER.md','MESHY_PIPELINE.md',f'meshy-3d-agent {MESHY_SKILL_VERSION}','R-ASSET-NO-REMAKE'):
        if term not in mt: errors.append(f'MESHY SKILL {mname} MISSING: {term}')
if MESHY_SKILL_VERSION not in ((root/'docs/assets/MESHY_INSTALL.md').read_text(encoding='utf-8') if (root/'docs/assets/MESHY_INSTALL.md').is_file() else ''):
    errors.append('MESHY INSTALL RECORD MISSING OR UNPINNED')
for path in [*(root/'.claude/skills/meshy-3d-generation').rglob('*'),*(root/'.claude/skills/meshy-3d-printing').rglob('*')]:
    if path.is_file() and path.suffix not in {'.md',''}: errors.append(f'MESHY SKILL HOLDS A NON-TEXT FILE: {path.relative_to(root)}')
gate_fm=re.match(r'\A---\n(.*?)\n---\n',(root/'.claude/agents/gate-reviewer.md').read_text(encoding='utf-8'),re.S)
if not gate_fm or not re.search(r'^skills:\n(?:\s+- .*\n)*?\s+- ponytail-review$', gate_fm.group(1)+'', re.M):
    errors.append('GATE REVIEWER DOES NOT PRELOAD ponytail-review')
import json
settings=json.loads((root/'.claude/settings.json').read_text(encoding='utf-8'))
for key in ('enabledPlugins','extraKnownMarketplaces','mcpServers','enableAllProjectMcpServers','enabledMcpjsonServers'):
    if key in settings: errors.append(f'UNREVIEWED SETTINGS KEY {key}: review it, then update this check')
# Hooks: only the team's own checks: PreToolUse on Bash, each running tools/hooks/warn.sh (warn only, always exits 0; Dave 25 Nov 2026,
# team audit step 4) or tools/hooks/lessons_block.sh (blocks a push on a known mistake; Dave 18 Dec 2026, R-TEAM-LESSONS).
# Any other hook, event or a blocking onFailure needs a reviewed change here.
WARN_HOOK=re.compile(r'^bash "\$\{CLAUDE_PROJECT_DIR\}/tools/hooks/(warn\.sh" (commit|push)|lessons_block\.sh")$')
hooks=settings.get('hooks',{})
groups=hooks.get('PreToolUse',[]) if isinstance(hooks,dict) else None
if not isinstance(groups,list) or set(hooks)-{'PreToolUse'}:
    errors.append('UNREVIEWED HOOK EVENT: only PreToolUse warn hooks are reviewed')
    groups=[]
for group in groups:
    handlers=group.get('hooks',[]) if isinstance(group,dict) and group.get('matcher')=='Bash' else [{'command':f'a group not on Bash: {group}'}]
    for h in handlers:
        if h.get('type','command')!='command' or not WARN_HOOK.fullmatch(str(h.get('command',''))) or 'onFailure' in h or 'args' in h:
            errors.append(f'UNREVIEWED HOOK: {h.get("command")}')
for path in sorted((root/'tools/hooks').glob('*.[ps][yh]')):   # warn only: the scripts never hand Claude Code a permission decision
    if 'permissionDecision' in path.read_text(encoding='utf-8',errors='replace'):
        errors.append(f'UNREVIEWED HOOK: {path.relative_to(root)} makes a permission decision')
for path in agent_files+skill_files:
    fm=re.match(r'\A---\n(.*?)\n---\n',path.read_text(encoding='utf-8'),re.S)
    if fm and re.search(r'^(hooks|mcpServers):', fm.group(1), re.M):
        errors.append(f'UNREVIEWED hooks/mcpServers IN FRONTMATTER: {path.relative_to(root)}')
for rel in ('.mcp.json','.claude-plugin','hooks/hooks.json'):
    if (root/rel).exists(): errors.append(f'UNREVIEWED PLUGIN/MCP CONFIG: {rel}')

if errors:
    print(f'FAIL: {len(errors)} package consistency findings')
    for e in errors: print(' -',e)
    sys.exit(1)
print(f'PASS: {len(core_rulebooks)} rulebooks, {len(required)} required files, {len(agent_files)} Claude Code agents, {len(skill_files)} skills')
print('PASS: frontmatter, known instruction collisions, authority markers, guardrail references')
print('PASS: Cowork skill ZIPs match, Ponytail pinned and ranked below the constitution, only the reviewed warn hooks and no plugins/MCP in shared settings, agent or skill frontmatter')
print('LIMIT: static checks only; no Cowork, GitHub write, PC, Godot or live Claude evaluation.')
