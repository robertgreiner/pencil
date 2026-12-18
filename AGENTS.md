# Working on Pencil

Routine changes do not need a pull request. Start from the current `main`, commit, and push the commit to a temporary `check/<topic>` branch. Once **macOS build and tests** passes, fast-forward `main` to that same commit and remove the temporary branch. If `main` has moved, incorporate the changes and test the new commit first. Never force-push or bypass the check.
