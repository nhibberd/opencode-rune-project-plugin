import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


def main():
    parser = argparse.ArgumentParser(description="Run plugin assertions in Rune's native Luau runtime.")
    parser.add_argument("rune", type=Path, help="Path to the opencode-desktop executable")
    args = parser.parse_args()
    executable = args.rune.expanduser().resolve()
    source = Path(__file__).resolve().parent
    with tempfile.TemporaryDirectory(prefix="rune-project-plugin-") as temporary:
        root = Path(temporary)
        plugin = root / "plugin"
        plugin.mkdir()
        for name in ["plugin.toml", "tree.luau", "tree.spec.luau", "session-menu.luau", "session-menu.spec.luau"]:
            shutil.copyfile(source / name, plugin / name)
        (plugin / "init.luau").write_text('''--!strict
local plugin = require("@opencode/plugin")
local ui = require("@opencode/ui")
require("@self/tree.spec")()
require("@self/session-menu.spec")()
return plugin.defineWindow(function(ctx)
    ctx:AddSlot({ id = "tests", at = "home.main", render = function()
        return ui.text("Project explorer assertions passed")
    end })
end)
''')
        environment = os.environ.copy()
        environment["RUNE_DIRS_ROOT"] = str(root / "gui")
        output = root / "tree.json"
        result = subprocess.run(
            [str(executable), "--plugin-dir", str(plugin), "--at", "2", "--tree", str(output)],
            env=environment, capture_output=True, text=True, timeout=45,
        )
        if result.returncode != 0:
            raise SystemExit(result.stdout + result.stderr)
        rendered = json.loads(output.read_text())
        assert "Project explorer assertions passed" in json.dumps(rendered), (
            "Native assertions did not pass:\n" + result.stdout + result.stderr
        )
    print("Project explorer assertions passed.")


if __name__ == "__main__":
    main()
