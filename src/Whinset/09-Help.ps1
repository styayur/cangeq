function Show-WhinsetHelp {
    param([string]$Topic = '')
    $topicKey = $Topic.ToLowerInvariant()
    if (-not $topicKey) {
        return @"
cangeq $($script:WhinsetVersion) - Windows Workstation Lifecycle Management

Usage:
  cangeq inspect [storage|software|runtimes|startup|workspace|all] [-Share] [-Json]
  cangeq capacity scan|budget|compare     cangeq projects discover|inspect|verify|recovery-plan
  cangeq workstation capture|refresh|preview  cangeq-GUI.cmd -Restore
  cangeq tasks register|list|advance|preview   cangeq snapshot   cangeq diff
  cangeq reconcile plan      cangeq handoff impact|export|import|record|report
  cangeq source-preflight -Project <directory> -TargetVersion <ref> [-Online -Repository <owner/name>]
  cangeq plan   [-Profile <name>] [-Package <key-or-id>] [-Exclude <key-or-id>] [-Group <group>] [-Json]
  cangeq apply  [-Profile <name>] [-Package <key-or-id>] [-Exclude <key-or-id>] [-Json]
  cangeq status [-RunId <id>] [-Json]
  cangeq doctor [-Json]
  cangeq resolve <query> [-Json]
  cangeq recover [-RunId <id>] [-Retry] [-Json]
  cangeq workspace [inspect|plan|validate|import|export|apply|snapshot] [-BlueprintPath <json>] [-Json]
  cangeq storage [inspect|validate|save|defaults] [-SettingsPath <draft.json>] [-Json]
  cangeq install-cli [-SettingsPath config/genesis.json]
  cangeq genesis inspect|prepare|resume [-SettingsPath <json>] [-HandoffPath <json>] [-Json]
  cangeq migration plan -DataRoot D:\OldWhinset -SettingsPath config/genesis.json [-Json]
  cangeq cancel [-RunId <id>] [-StateDirectory <path>] [-Json]
  cangeq contract [-Json]
  cangeq version
  cangeq foundation plan|apply|doctor [-Profile Foundation|WHUT|Custom] [-Package <key>] [-Json]
  cangeq foundation fetch -ArtifactDirectory <path> [-Offline] [-Package <key>]
  cangeq foundation repair
  cangeq update check|plan|apply [-Package <key>] [-Json]

Core options:
  -Profile Custom|Minimal|Developer|AI|Engineering|Full|Foundation  Explicit profile; ordinary CLI defaults to config/genesis.json
  -Package <key-or-id>                               Exact keys/Source:Id; PowerShell array or comma-separated
  -Exclude <key-or-id>                               Exact keys to exclude; array or comma-separated
  -Group <group>                                     Select Core, Developer, AI, Engineering, Personal, Optional or Foundation
  -IncludePersonal                                   Add the Personal group
  -SkipStoreApps                                     Exclude msstore packages
  -Stage Auto|WindowsBase|Development                Limit package stages (default Auto)
  -ConfigureEnvironment                              Add user/admin environment operations
  -SettingsPath config/genesis.json                  Independent apps/data/cache/state roots; default desktop and CLI
  -DataRoot D:\Whinset                               Explicit legacy single-root layout
  -AllowSystemInstall                                Legacy only; normal SplitRoots uses native vendor locations where needed
  -PythonVersion 3.15                                Stable Python branch for uv; project pins are preserved
  -SkipCondaInit                                     Do not add conda initialization to PowerShell profiles
  -EnableWsl                                        Enable WSL prerequisites, runtime and Ubuntu
  -EnableDocker                                     Enable WSL and install Docker Desktop
  -DockerSmokeTest                                  Run docker hello-world after installation
  -Json                                              Emit one structured JSON document
  -EventsPath <path\events.jsonl>                    Also write the versioned JSONL realtime event protocol to this file
  -Help, -?                                          Show this help

Examples:
  cangeq plan -SettingsPath config/genesis.json
  cangeq genesis inspect -SettingsPath config/genesis.json
  cangeq plan -Package Notepad3 -DataRoot D:\Whinset
  cangeq plan -Package fnm,uv -DataRoot D:\Whinset -ConfigureEnvironment
  cangeq apply -Profile Minimal
  cangeq resolve chrome
  cangeq status
  cangeq doctor
  cangeq recover -Retry

Topics: source-preflight, plan, apply, status, doctor, resolve, recover, storage, workspace, install-cli, version, foundation, update, genesis, migration, security, cancel, contract, events, exit-codes, automation.
Run 'cangeq help apply', 'cangeq help security', 'cangeq help exit-codes' or 'cangeq help automation' for details.
"@
    }
    switch ($topicKey) {
        'source-preflight' { return 'cangeq source-preflight -Project <absolute directory> -TargetVersion <ref> [-RequiredFile <relative path>] [-RecoveryCopy <directory>] [-Completed] [-Online -Repository <owner/name>] [-OutputPath <new.json>]. Offline JSON by default. Read the evidence before deciding what to preserve. No session log, installation or elevation.' }
        'plan' { return "cangeq plan`n`nBuilds and validates a deterministic execution plan without creating installation run state or requesting UAC; a session log is saved. WinGet inventory is read-only. Use -Offline to skip inventory." }
        'apply' { return "Ordinary apply starts work and accepts agreements, including when -AcceptAgreements is omitted. Preview with plan or apply -PlanOnly. Optional -ExpectedReviewHash <plan.ReviewHash> requires -AcceptAgreements and a freshly matching core plan.`ncangeq apply`n`nRebuilds the plan, executes user operations in the current user context, then performs every elevated operation in one elevated worker. UAC is requested once only when elevated work remains. Exit 3010 means restart and then run 'cangeq recover -Retry'." }
        'status' { return "cangeq status [-RunId <id>]`n`nShows the latest or selected run, operation results, recovery state and read-only legacy SetupNewPC state." }
        'doctor' { return "cangeq doctor`n`nRuns read-only environment checks for Windows 11, architecture, PowerShell, WinGet, sources, catalog, plan engine, state compatibility and restart state." }
        'resolve' { return "cangeq resolve <query>`n`nShows package Keys, names, vendors, exact Source:Id identities, architecture, scope and privilege. Display names are never accepted as installation selectors." }
        'recover' { return "cangeq recover [-RunId <id>] [-Retry]`n`nShows pending operations and recovery limits. -Retry uses the saved, reconstructed and hash-verified plan. If a restart is still required in the same boot, it returns 3010 instead of continuing." }
        'workspace' { return 'workspace inspect lists eligible drives. Choose -Drive F -Role Workspace with export -OutputPath draft.json, or supply -BlueprintPath to import, validate, plan or export. Directory-only apply requires -BlueprintPath, -ConfirmCreate and -ExpectedReviewHash from the current plan. snapshot [-BlueprintPath file] [-OutputPath new.json] observes installed software without running it.' }
        'storage' { return "cangeq storage inspect|validate|save|defaults [-SettingsPath <draft.json>]`n`nReads, validates and saves the managed storage settings document (state-root settings.json, or CANGEQ_STORAGE_CONFIG or WHINSET_STORAGE_CONFIG when set). validate and save take a candidate layout from -SettingsPath or an inline -Storage object, rebind volumes live, and never create, move or delete managed directories, software or user data beyond the state directory that hosts the settings file. LegacyDataRoot layouts are read-only here. A successful save invalidates previously generated plans." }
        'foundation' { return "cangeq foundation plan|apply|doctor|fetch|repair`nDefault Foundation: PowerShell7, ClashVerge, Bitwarden. -Profile WHUT adds WUTNet; -Package selects individual capabilities. Shares -SettingsPath/Storage with development; explicit -DataRoot keeps legacy layout. Fetch downloads pinned assets, never runs installers. -Offline accepts local pinned WUTNet only and verifies local rescue assets. Read README.md." }
        'update' { return "cangeq update check|plan|apply`nFoundation maintenance only. Default check inspects installed capabilities and reviewed pins. Apply executes the requested update; WUTNet can only move to a reviewed pin, PowerShell7 uses exact WinGet upgrade, Bitwarden/Clash retain native update. No subscription or password access." }
        'genesis' { return "cangeq genesis inspect|prepare|resume`nInspect is read-only. Prepare stages pinned, hash-verified material; it never executes it. Resume validates data-only handoff in the real desktop user and returns a fresh settings request. Use Start-cangeq.cmd to select and install. WinPE currently supports inspection only. No automatic resume task is created." }
        'migration' { return "cangeq migration plan -DataRoot D:\OldWhinset -SettingsPath config/genesis.json`nRead-only role mapping and historical state review. Existing software, projects, credentials and old authorization are never moved or imported automatically. Generate a fresh plan after review with the current cangeq version." }
        'security' { return "Privilege model`n`nPackage privilege and scope are explicit catalog fields. User configuration remains in the original account; elevated installers run in one validated worker. uv installation joins that batch because its actual installer can require the VC++ system runtime. The worker reconstructs an allowlisted plan from the local catalog, validates identity/storage paths and never executes arbitrary plan-provided PowerShell. Normal same-user UAC is required and never bypassed. No automatic rollback is claimed." }
        'cancel' { return "cangeq cancel [-RunId <id>]`n`nRequests cooperative cancellation of the selected (default: latest) run. cangeq stops scheduling new operations. An installer that is already running is left to finish; cangeq never force-kills installer processes." }
        'version' { return "cangeq version [-Json]`n`nPrints the cangeq product version including prerelease label, PowerShell edition and version. -Json also includes the repository root." }
        'install-cli' { return "cangeq install-cli [-SettingsPath config/genesis.json]`n`nInstalls the portable cangeq CLI into the Cli storage role root (current/previous atomic swap with rollback on failure) and appends current to the User PATH if missing. Copies files and edits User PATH only: it never registers services, scheduled tasks or autostart Run keys. Refuses storage volumes that fail validation." }
        'exit-codes' { return "Exit codes`n`n0 Success (verified/reused as planned); 1 OperationFailed (one or more operations failed or verification failed, see Contract.Items State InstalledUnverified vs InstallFailed); 2 InvalidInput (bad arguments, unknown command/help topic, invalid settings or storage configuration); 3 Canceled (cooperative cancellation observed at a scheduling checkpoint); 4 ElevationDenied (same-user UAC declined or elevation transport denied); 5 Unhealthy (doctor found environment blockers); 3010 RebootRequired (restart Windows, then run 'cangeq recover -Retry')." }
        'automation' { return "Agent and automation contract`n`nAlways invoke cangeq.ps1 with -Json and read stdout as UTF-8 JSON (never parse human progress text). Except for source-preflight and Stewardship, pass -EventsPath <dir>\events.jsonl to stream versioned JSONL events (leaf name must be exactly events.jsonl); Progress is Indeterminate=true when the installer exposes no percentage. Use 'cangeq contract -Json' for machine-readable command list, item states and exit codes, 'cangeq help exit-codes' for exit code meanings, and config/settings.schema.json (JSON Schema Draft 2020-12) for -SettingsPath files. Full guide and copy-paste examples: docs/agent-automation.md." }
        'contract' { return "cangeq contract [-Json]`n`nPrints the stable interface contract: command list, exit codes, item states and the JSONL realtime event protocol names. Protocol and result schema details are in docs/interface-contract.md." }
        'events' { return "Realtime events`n`nExcept for source-preflight and Stewardship, pass -EventsPath <dir>\events.jsonl to any command to also receive the versioned JSONL event protocol (session.started, environment.checked, plan.generated, package.detected, package.started, package.progress, package.completed, package.failed, elevation.required, elevation.denied, restart.required, cancellation.requested, session.completed). Progress without a known percentage is reported as indeterminate, never as a fabricated percent. See docs/interface-contract.md." }
        default { throw "Unknown help topic: $Topic" }
    }
}
