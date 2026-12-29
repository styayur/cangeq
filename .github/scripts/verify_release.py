"""Bind the pinned PFGAV producer to the same repository after its rename."""
import argparse
import json
import os
from pathlib import Path
import sys


def renamed_scope(scope, live):
    # The pinned policy predates the rename. Only the existing admission can move.
    if (scope.get("whinset") != 1378504882 or "cangeq" in scope
            or live["id"] != scope["whinset"] or live["owner"]["id"] != 324560549
            or live["full_name"] != "styayur/cangeq" or live["private"]):
        raise ValueError("Unexpected repository identity or admission")
    return {"cangeq": scope["whinset"]}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("phase", choices=("preflight", "published"))
    phase = parser.parse_args().phase
    workspace = Path(os.environ["GITHUB_WORKSPACE"]).resolve()
    payload = workspace / "payload"
    if payload.resolve() != payload or workspace not in payload.parents:
        raise ValueError("External payload")
    trust = workspace / ".release-trust"
    sys.path.insert(0, str(trust / "scripts"))
    import producer

    scope = json.loads((trust / "policy/observation-scope.json").read_bytes())
    admission = renamed_scope(scope, producer.api("repositories/1378504882"))
    record = producer.identity(os.environ, admission, "release.yml")
    rows = producer.gate(payload, "SHA256SUMS.txt", phase, record)
    print(json.dumps(dict(phase=phase, build=record, subjects=rows), sort_keys=True))


if __name__ == "__main__":
    main()
