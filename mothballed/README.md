# Mothballed

Kept, not installed, not updated. Owner ruling 2026-12-12: Meta deprecated Muse
Spark 1.3 Contributor and the non-Contributor model costs too much, so the Muse
reviewer is mothballed. The [archived ask-muse skill](skills/ask-muse/SKILL.md)
is the last shipped version. Installers quarantine (never delete) installed
copies and skip the Muse Code install/update
step. To revive: move the skill back to `skills/shared/` and restore the
Muse Code install stage in `install.sh` and `bin/install-ai-devops-windows.ps1`.
