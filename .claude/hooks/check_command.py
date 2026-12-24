"""Claude Code runs this before every shell command. Exit code 2 blocks the command."""

import json
import sys
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PROJECT))
sys.dont_write_bytecode = True

from guardrails.command_policy import find_violation  # noqa: E402

BLOCK = 2


def main() -> int:
    try:
        command = json.load(sys.stdin)["tool_input"]["command"]
        violation = find_violation(command, PROJECT)
    except Exception as error:
        violation = f"The command could not be checked ({type(error).__name__})."
    if violation is None:
        return 0
    print(f"{violation} See AGENTS.md for what agents may run.", file=sys.stderr)
    return BLOCK


sys.exit(main())
