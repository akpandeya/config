# Sandboxed coder

Runs a pi coding model on a throwaway copy of a repository. Its shell commands run
under macOS `sandbox-exec` with no internet and no access to your home folder
beyond the copy and a few tool folders; its file tools are confined to the copy.

    coder.sh <run-name> <repo-dir> <git-ref> <prompt-file>
    coder-free-first.sh <same arguments>   # free models first, then paid

Work copies are in `~/.cache/sandbox-coder/<run-name>/`. Run anything the model
wrote only through that folder's `inbox.sh` until you have reviewed it.

## What it can test
- Gradle (Android): private offline copy of the toolchain and dependency cache.
- Python with `uv` (`pyproject.toml`): `uv sync` runs once, before the model starts.
- Anything else: the model can edit, but no dependencies are installed.

To add a project type, install its dependencies during setup (outside the model's
run) and give the sandbox read access to only that toolchain.

pi itself runs outside the sandbox, because it needs its key to call the model.
