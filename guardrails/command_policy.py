"""Decides whether an AI agent may run a shell command. AGENTS.md describes the same rules."""

from __future__ import annotations

import re
from dataclasses import dataclass, replace
from pathlib import Path, PurePosixPath

from guardrails.shell import UNKNOWN, Script, parse
from guardrails.terraform_tests import find_unsafe_test

TERRAFORM_TOOLS = {"terraform", "tofu", "terragrunt"}
CLOUD_TOOLS = {"aws", "az", "azd"}
GUARDED_TOOLS = TERRAFORM_TOOLS | CLOUD_TOOLS | {"gh"}
SHELLS = {"bash", "dash", "fish", "ksh", "sh", "zsh"}
# These treat their arguments as text or paths and never start them.
TEXT_TOOLS = {
    "cat", "cp", "diff", "echo", "grep", "head", "ls", "mkdir", "mv", "printf", "rg", "rm", "sed",
    "tail", "touch", "wc",
}  # fmt: skip
# These take paths. For every other program, a guarded name in the arguments counts as its use.
PATH_TOOLS = {
    "[", "[[", "brew", "code", "du", "for", "tar", "test", "tree", "trivy", "type", "which",
}  # fmt: skip
GIT_LAUNCHERS = {"bisect", "filter-branch", "rebase", "submodule"}

ALLOWED_TERRAFORM_COMMANDS = {"fmt", "init", "providers", "test", "validate", "version"}
ALLOWED_GH_COMMANDS = {
    "auth": {"status"},
    "issue": {"comment", "create", "list", "status", "view"},
    "label": {"list"},
    "pr": {"checkout", "checks", "comment", "create", "diff", "edit", "list", "status", "view"},
    "release": {"list", "view"},
    "repo": {"clone", "list", "view"},
    "run": {"download", "list", "view", "watch"},
    "search": {"code", "commits", "issues", "prs", "repos"},
    "workflow": {"list", "view"},
}
GIT_OPTIONS_WITH_VALUE = {
    "-C", "-c", "--config-env", "--exec-path", "--git-dir", "--namespace", "--work-tree",
}  # fmt: skip

ASSIGNMENT = re.compile(r"\w+\+?=")
SHELL_KEYWORDS = {"!", "{", "}", "do", "elif", "else", "if", "then", "time", "until", "while"}
GUARDED_NAME = re.compile(rf"\b({'|'.join(sorted(GUARDED_TOOLS))})\b")
CONTAINER_IMAGE = re.compile(r"(?:^|/)(terraform|opentofu|terragrunt|aws-cli|azure-cli)([:@].*)?$")
TOOL_IN_IMAGE = {"opentofu": "tofu", "aws-cli": "aws", "azure-cli": "az"}
CLOUD_SETTING = re.compile(r"(AWS|ARM|AZURE|TF_CLI)_\w+(\+?=.*)?$", re.DOTALL)
PUSHES_MAIN = re.compile(
    r"(^|[:+])(refs/)?(heads/)?main$|\*$|^\+?:$|^--(all|branches|mirror)$"
)
CANNOT_CHANGE_CODE = re.compile(r"\d$|/dev/null$|[\w./-]+\.(log|txt)$")


@dataclass(frozen=True)
class Place:
    project: Path
    directories: frozenset[Path]
    """Where the command may be. A `cd` can fail or end with a subshell, so none is dropped."""
    may_test: bool = False
    """Whether nothing next to a test could change it after this check has read it."""

    def after_cd(self, target: str) -> Place:
        moved = {directory / target for directory in self.directories}
        return replace(self, directories=self.directories | moved)

    def is_inside_project(self) -> bool:
        project = self.project.resolve()
        return all(
            path.resolve().is_relative_to(project) and not re.search(r"[$~]|\.terraform", str(path))
            for path in self.directories
        )


def find_violation(command: str, project: Path, directory: Path | None = None) -> str | None:
    """Returns why the command is refused, or None when it is allowed."""
    return check_code(command, Place(project, frozenset({directory or project})))


def check_code(command: str, place: Place) -> str | None:
    try:
        script = parse(command)
        commands = [skip_prefix(words) for words in script.commands]
        code = list(script.substitutions)
        if any(reads_code_from_somewhere_else(words) for words in commands):
            code += texts(script)
    except ValueError:
        if GUARDED_NAME.search(command):
            return "The command cannot be parsed, so it cannot be checked."
        return None

    for part in code:
        if len(part) < len(command) and (violation := check_code(part, place)):
            return violation

    place = replace(place, may_test=runs_only_a_test(script))
    for words, all_words in zip(commands, script.commands):
        is_text = words and program_name(words[0]) in TEXT_TOOLS | {"gh", "git"}
        if not is_text and any(map(CLOUD_SETTING.match, all_words)):
            return "Agents may not set variables of a cloud or of the Terraform command line."
        if violation := check_command(words, place):
            return violation
        if words and words[0] in {"cd", "pushd"}:
            place = place.after_cd(words[1] if len(words) > 1 else UNKNOWN)
    return None


def reads_code_from_somewhere_else(words: list[str]) -> bool:
    """Whether a command starts a shell that runs more than the file or text it names."""
    if words and words[0] in {".", "eval", "source"}:
        arguments = words[1:]
    elif is_text_only(words) or not SHELLS & set(map(program_name, words)):
        return False
    else:
        start = next(i for i, word in enumerate(words) if program_name(word) in SHELLS)
        arguments = words[start + 1 :]
    named = [word for word in arguments if not word.startswith("-")]
    return not named or "-s" in arguments or any(re.search(r"\$|^/dev/", word) for word in named)


def texts(script: Script) -> list[str]:
    """What could reach a shell that a script starts, for example through a pipe."""
    found = script.inputs + [" ".join(skip_prefix(words)[1:]) for words in script.commands]
    for code in script.substitutions:
        found += texts(parse(code))
    return found


def runs_only_a_test(script: Script) -> bool:
    if script.substitutions or not all(map(CANNOT_CHANGE_CODE.match, script.outputs)):
        return False
    steps = "".join(kind_of_step(words) for words in script.commands if words)
    return re.fullmatch("[cs]*tf*", steps) is not None


def kind_of_step(words: list[str]) -> str:
    while words[0] == "time" or words[0].startswith("TF_LOG="):
        words = words[1:] or [""]
    if words[0] == "cd" and len(words) == 2 and not words[1].startswith("-"):
        return "c"
    if words[0] in {"cat", "echo", "grep", "head", "jq", "tail", "wc"}:
        return "f"
    if words[0] == "tee" and all(map(CANNOT_CHANGE_CODE.match, words[1:])):
        return "f"
    if program_name(words[0]) in TERRAFORM_TOOLS:
        command = next((word for word in words[1:] if not word.startswith("-")), "")
        return {"fmt": "s", "init": "s", "validate": "s", "test": "t"}.get(command, "?")
    return "?"


def skip_prefix(words: list[str]) -> list[str]:
    for index, word in enumerate(words):
        if word not in SHELL_KEYWORDS and not ASSIGNMENT.match(word):
            return words[index:]
    return []


def program_name(word: str) -> str:
    """In lower case, because macOS starts `TERRAFORM` too."""
    if image := CONTAINER_IMAGE.search(word):
        return TOOL_IN_IMAGE.get(image[1], image[1])
    return PurePosixPath(word).name.lower()


def check_command(words: list[str], place: Place) -> str | None:
    if not words:
        return None
    program, arguments = program_name(words[0]), words[1:]
    if program in GUARDED_TOOLS:
        return check_guarded_tool(program, arguments, place)
    if program == "git" and (violation := check_git(arguments)):
        return violation
    if is_text_only(words):
        return None
    if program == "find":
        start = next(i for i, word in enumerate(arguments) if word.startswith(("-exec", "-ok")))
        arguments = arguments[start:]
    if program == "xargs":
        arguments = [*arguments, UNKNOWN]
    for index, word in enumerate(arguments):
        name = program_name(word)
        rest = arguments[index + 1 :]
        if name in GUARDED_TOOLS and program not in PATH_TOOLS:
            if violation := check_guarded_tool(name, rest, place):
                return violation
        if GUARDED_NAME.search(word) and re.search(r"\s", word):
            if violation := check_text(word, place):
                return violation
    return None


def is_text_only(words: list[str]) -> bool:
    """Whether a command treats its arguments as text, and starts none of them."""
    if not words:
        return True
    program, arguments = program_name(words[0]), words[1:]
    if program == "command":
        return arguments[:1] == ["-v"]
    if program == "find":
        return not any(word.startswith(("-exec", "-ok")) for word in arguments)
    if program == "git":
        return git_command(arguments)[:1] not in [[name] for name in GIT_LAUNCHERS]
    if program == "mise":
        return not {"exec", "x"} & set(arguments)
    return program in TEXT_TOOLS | {"gh"}


def check_text(text: str, place: Place) -> str | None:
    """Checks an argument that may be shell code, or code in another language that contains it."""
    parts = [text, text.partition("=")[2], *re.findall(r"[\"']([^\"']+)[\"']", text)]
    violations = (check_code(part, place) for part in parts)
    return next(filter(None, violations), None)


def check_guarded_tool(program: str, arguments: list[str], place: Place) -> str | None:
    if program in TERRAFORM_TOOLS:
        return check_terraform(arguments, place)
    if program == "gh":
        return check_gh(arguments)
    return f"Agents do not use '{program}'." if arguments else None


def check_terraform(arguments: list[str], place: Place) -> str | None:
    arguments = [re.sub(r"^--", "-", word) for word in arguments]
    words = [word for word in arguments if not word.startswith("-")]
    asks_for_help = {"-help", "-h"} & set(arguments) and "-" not in arguments
    if not words or asks_for_help:
        return None
    command = words[0]
    if command not in ALLOWED_TERRAFORM_COMMANDS:
        return f"Agents may not run 'terraform {command}'."
    if command != "fmt" and UNKNOWN in arguments:
        return f"The arguments of 'terraform {command}' cannot be checked."
    if command == "providers" and words[1:2] != ["lock"]:
        return "Agents may only run 'terraform providers lock'."
    if command == "init":
        if any(word.startswith("-from-module") for word in arguments):
            return "Agents may not run 'terraform init' with -from-module."
        backend = {word for word in arguments if re.match(r"-backend(=|$)", word)}
        if backend != {"-backend=false"}:
            return "Agents may only run 'terraform init' with -backend=false."
    if command == "test":
        return check_terraform_test(arguments, place)
    return None


def check_terraform_test(arguments: list[str], place: Place) -> str | None:
    if any(word.startswith(("-cloud-run", "-test-directory")) for word in arguments):
        return "Agents may only run the tests in this project, on this machine."
    for word in arguments:
        if word.startswith("-chdir="):
            place = place.after_cd(word[len("-chdir=") :])
    if not place.may_test:
        return "Agents may only run 'terraform test' on its own or after 'cd <directory>'."
    if not place.is_inside_project():
        return "Agents may only run 'terraform test' in a directory of this project."
    return find_unsafe_test(place.project)


def check_gh(arguments: list[str]) -> str | None:
    if arguments[-1:] == ["--help"] and not any(word.startswith("-") for word in arguments[:-1]):
        return None
    arguments = skip_repository(arguments)
    if not arguments or arguments[0] in {"--version", "help", "version"}:
        return None
    group, rest = arguments[0], skip_repository(arguments[1:])
    # An option in front of the command can hide which command it is.
    command = rest[0] if rest else ""
    if group == "auth" and rest[1:] and not re.fullmatch(r"--hostname[ =]\S+", " ".join(rest[1:])):
        return "Agents may run 'gh auth status' without options, because one shows the token."
    if command in ALLOWED_GH_COMMANDS.get(group, set()):
        return None
    return f"Agents may not run 'gh {group} {command}'."


def skip_repository(arguments: list[str]) -> list[str]:
    if arguments[:1] in (["-R"], ["--repo"]):
        return arguments[2:]
    if arguments and arguments[0].startswith("--repo="):
        return arguments[1:]
    return arguments


def git_command(arguments: list[str]) -> list[str]:
    """Skips the options of git itself, such as `-C <path>`."""
    previous = ""
    for index, word in enumerate(arguments):
        if not word.startswith("-") and previous not in GIT_OPTIONS_WITH_VALUE:
            return arguments[index:]
        previous = word
    return []


def check_git(arguments: list[str]) -> str | None:
    command = git_command(arguments)
    if command[:1] == ["push"] and any(PUSHES_MAIN.search(word) for word in command[1:]):
        return "Agents may not push to 'main'."
    return None
