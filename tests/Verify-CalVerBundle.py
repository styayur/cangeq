"""Check the built ZIP independently of the PowerShell source and packaging process."""
import argparse
import json
from pathlib import Path, PurePosixPath
import re
import zipfile


def verify(path: Path, tag: str) -> None:
    match = re.fullmatch(r'v([2-9][0-9]{3}\.(?:[1-9]|1[0-2])\.(?:0|[1-9][0-9]*))(?:-(beta|rc)\.[1-9][0-9]*)?', tag)
    if not match or not re.fullmatch(r'cangeq-' + re.escape(tag) + r'(?!-(?:beta|rc)\.)(?:-[A-Za-z0-9]+(?:[.-][A-Za-z0-9]+)*)?\.zip', path.name):
        raise ValueError('Expected an exact cangeq CalVer asset name')
    core, channel = match.groups()
    version = tag[1:]
    with zipfile.ZipFile(path) as archive:
        names = archive.namelist()
        if archive.testzip() or len(names) != len({name.casefold() for name in names}):
            raise ValueError('Damaged ZIP or duplicate archive paths')
        for name in names:
            parts = PurePosixPath(name).parts
            if (name.startswith('/') or '..' in parts or '\\' in name or ':' in name or
                    {part.casefold() for part in parts} & {'.git', '__pycache__', '.env', 'system-audit.md',
                    'inventory.json', 'baseline.json', 'source-recovery.md', 'projects.csv', 'candidate.md',
                    'settings.json', 'state.json', 'storage.json', 'development.json', 'events.jsonl'} or
                    name.lower().endswith(('.exe', '.dll', '.msi', '.pem', '.key', '.pfx', '.log', '.tmp', '.pyc')) or
                    name.startswith('config/my-') or name == 'beatwin.txt'):
                raise ValueError(f'Unexpected archive member: {name}')
        matrix_name = f'docs/acceptance/windows-{tag}.json'
        required = {
            'scripts/Steward.ps1', 'scripts/Steward.Common.ps1', 'scripts/StewardInspect.ps1',
            'scripts/StewardScan.cs', 'scripts/StewardStorage.ps1', 'scripts/StewardProjects.ps1',
            'scripts/StewardTasks.ps1', 'scripts/StewardReview.ps1', 'scripts/StewardHandoff.ps1',
            'ui/Architecture.xaml', 'ui/Architecture.ps1', 'ui/Architecture.Worker.ps1',
            'src/Whinset/00-Access.ps1', 'src/Whinset/09-Architecture.ps1',
            'scripts/Architecture.ps1', 'scripts/ArchitectureInventory.ps1', 'tests/Run-Architecture.ps1',
            'tests/Run-ArchitectureTransfer.ps1', 'docs/assets/architecture.png', 'START-HERE.zh-CN.txt',
            'ui/Steward.xaml', 'ui/Whinset.Gui.Steward.ps1', 'docs/assets/brand/logo-mark.svg',
            'docs/stewardship.md', 'docs/day-of.md', 'docs/inspect-storage.md', 'docs/projects-tasks.md',
            'tests/Run-StewardInspect.ps1', 'tests/Run-StewardProjects.ps1', 'tests/Run-StewardReview.ps1',
            'tests/Run-StewardGui.ps1', 'tests/Run-StewardBundle.ps1', 'tests/website.cjs',
            'Run.bat', 'README.md', 'README.zh-CN.md', 'docs/README.zh-CN.md', 'docs/cli.md',
            'docs/gui.md', 'docs/workspace.md', 'docs/bootstrap.md', 'SECURITY.md',
            'ui/Whinset.Gui.xaml', 'ui/Whinset.Gui.ps1', 'ui/Whinset.Gui.Model.ps1',
            'src/Whinset.psm1', 'src/Whinset/10-Cli.ps1', 'scripts/Source-Preflight.ps1', 'scripts/CalVer.ps1', 'scripts/Bootstrap.ps1',
            'docs/cangeq.md', 'docs/source-preflight.md', matrix_name, f'docs/releases/{tag}.md',
            'tests/Run-CalVerTests.ps1', 'tests/Run-SourcePreflightTests.ps1', 'tests/Run-CangeqTests.ps1',
        }
        for brand in ('cangeq', 'Whinset'):
            required.update({f'{brand}-GUI.cmd', f'Start-{brand}.cmd', f'Prepare-{brand}.cmd'})
            required.update(f'{brand.lower()}.{ext}' for ext in ('cmd', 'nu', 'ps1', 'sh'))
        missing = required.difference(names)
        if missing:
            raise ValueError(f'Missing from archive: {sorted(missing)}')

        def text(name: str) -> str:
            return archive.read(name).decode('utf-8-sig')

        metadata = json.loads(text('cangeq-release.json'))
        if metadata != dict(Product='cangeq', Tag=tag, Version=version, ModuleVersion=core,
                            Channel=channel or 'stable', Prerelease=bool(channel), Archive=path.name):
            raise ValueError('Archive metadata differs from the requested release')
        if (re.findall(r"(?m)^\$script:WhinsetVersion\s*=\s*'([^']+)'\s*$", text('src/Whinset/00-Constants.ps1')) != [version] or
                re.findall(r"(?m)^\s*ModuleVersion\s*=\s*'([^']+)'\s*$", text('src/Whinset.psd1')) != [core] or
                json.loads(text('config/packages.json'))['CatalogVersion'] != version or
                json.loads(text('config/foundation.json'))['Version'] != version):
            raise ValueError('Inconsistent versions inside the archive')
        matrix = json.loads(text(matrix_name))
        if matrix['Release'] != tag or (channel and matrix['StableEligible'] is not False):
            raise ValueError('Acceptance matrix refers to another release or channel')
        if not matrix['Checks']:
            raise ValueError('Missing acceptance checks')
        for check in matrix['Checks']:
            if check['Status'] == 'PASS' and check.get('Evidence') not in names:
                raise ValueError(f"Acceptance evidence missing from ZIP: {check['Id']}")


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('archive', type=Path)
    parser.add_argument('tag')
    args = parser.parse_args()
    verify(args.archive, args.tag)
