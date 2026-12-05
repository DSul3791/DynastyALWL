#!/usr/bin/env bash
# Leaves the bought animal models (assets/animals, Git LFS since 23 Nov 2026) out of this clone: test clones, cloud sessions, Lane B and CI
# need none of them (nor the Meshy models in assets/models, data/look/model_files.json), and each full download is about 2.6 GB of the free 10 GiB a month of LFS downloads. The folder is then absent, as it was
# before the models were in the repository, so the game draws its code-built animals (data/animals/models.json) and Godot never meets an
# LFS pointer stub. Run once in a clone, best one made with GIT_LFS_SKIP_SMUDGE=1 (so nothing is downloaded at all):
#   GIT_LFS_SKIP_SMUDGE=1 git clone <url> && cd DynastyALWL && tools/skip_models.sh
# Undo (to get the models): git sparse-checkout disable && git config --unset lfs.fetchexclude && git lfs pull
# It sets repository-wide git config: run it in the main clone, not in a worktree of a clone that should keep the models.
# The caravan's wagons and trainers' bodies (assets/props/caravan, assets/character/Trainers) too: stand-in wagons and stand-in bodies are drawn.
# The starter tool models (assets/tools/starter, Meshy, LFS since 4 Dec 2026) are left out too: the tools are then drawn by their procedural
# shapes (basic_look.gd _model_mesh: a missing model draws the procedural shape), and Godot never imports an LFS pointer. Under Git Bash on
# Windows MSYS_NO_PATHCONV=1 keeps the '/...' sparse patterns from being turned into C:/Program Files/Git/... paths.
set -e
export MSYS_NO_PATHCONV=1
cd "$(git rev-parse --show-toplevel)"
git config lfs.fetchexclude 'assets/animals/**,assets/models/**,assets/tools/starter/**,assets/props/caravan/**,assets/character/Trainers/**'
git sparse-checkout set --no-cone '/*' '!/assets/animals/' '!/assets/models/' '!/assets/tools/starter/' '!/assets/props/caravan/' '!/assets/character/Trainers/'
for dir in assets/animals assets/models assets/tools/starter assets/props/caravan assets/character/Trainers; do
	if [ -e "$dir" ]; then
		echo "skip_models: $dir is still here (files git does not track?); look in it before deleting anything" >&2
		exit 1
	fi
done
echo "skip_models: assets/animals, assets/models, assets/tools/starter and the caravan's models left out of this clone (no LFS download, code-built animals, looks and starter tools)"
