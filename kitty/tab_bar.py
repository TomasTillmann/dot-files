import os


def _git_branch(cwd: str) -> str | None:
    # Read HEAD directly instead of spawning git: the tab bar redraws often.
    path = cwd
    while True:
        dot_git = os.path.join(path, ".git")
        if os.path.isdir(dot_git):
            git_dir = dot_git
            break
        if os.path.isfile(dot_git):  # worktree / submodule: ".git" is a "gitdir: <path>" pointer
            try:
                with open(dot_git) as f:
                    git_dir = f.read().strip().removeprefix("gitdir: ")
            except OSError:
                return None
            git_dir = os.path.join(path, git_dir)
            break
        parent = os.path.dirname(path)
        if parent == path:
            return None
        path = parent
    try:
        with open(os.path.join(git_dir, "HEAD")) as f:
            head = f.read().strip()
    except OSError:
        return None
    if head.startswith("ref: refs/heads/"):
        return head.removeprefix("ref: refs/heads/")
    return head[:7]  # detached HEAD


def draw_title(data) -> str:
    cwd = data["tab"].active_wd or ""
    name = cwd.rstrip("/").rsplit("/", 1)[-1] or "/"
    branch = _git_branch(cwd) if cwd else None
    return f"{name} ({branch})" if branch else name
