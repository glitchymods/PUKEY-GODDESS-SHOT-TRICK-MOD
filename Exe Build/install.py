"""Pukey Cheats installer for Windows. Keep this file next to the "ue4ss" folder from the mod ZIP.

  python install.py              install (downloads UE4SS from its official GitHub if missing)
  python install.py --uninstall  remove this mod only
You can also pass the game folder:  python install.py "D:\\Games\\PUKEY_GODDESS_SHOT_TRICK"
"""
import datetime, hashlib, io, json, os, re, shutil, subprocess, sys, urllib.request, zipfile
from pathlib import Path

GAME = "PUKEY_GODDESS_SHOT_TRICK"
EXE = GAME + "-Win64-Shipping.exe"
API = "https://api.github.com/repos/UE4SS-RE/RE-UE4SS/releases/tags/experimental-latest"
HERE = Path(__file__).resolve().parent


def find_win64(folder):
    """Return the folder holding the game's exe, given the game folder or anything just above it."""
    for base in (folder, folder / GAME, folder / GAME / GAME):
        for win64 in (base, base / "Binaries" / "Win64"):
            if (win64 / EXE).is_file():
                return win64
    return None


def steam_folders():
    try:
        import winreg
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Valve\Steam") as key:
            steam = Path(winreg.QueryValueEx(key, "SteamPath")[0])
        text = (steam / "steamapps" / "libraryfolders.vdf").read_text(encoding="utf-8", errors="ignore")
    except (ImportError, OSError):
        return []
    libraries = [steam] + [Path(p.replace("\\\\", "\\")) for p in re.findall(r'"path"\s+"([^"]+)"', text)]
    return [game for lib in libraries for game in (lib / "steamapps" / "common").glob("*") if game.is_dir()]


def locate(args):
    for folder in [Path(a) for a in args] + steam_folders():
        found = find_win64(folder)
        if found:
            return found
    typed = input("Game not found. Drag the game folder here and press Enter: ").strip().strip('"')
    found = find_win64(Path(typed)) if typed else None
    if not found:
        sys.exit("Could not find " + EXE + " there.")
    return found


def game_running():
    if os.name != "nt":
        return False
    out = subprocess.run(["tasklist"], capture_output=True, text=True, errors="ignore").stdout
    return GAME[:20].lower() in out.lower()


def install_ue4ss(win64):
    if (win64 / "dwmapi.dll").is_file() and (win64 / "ue4ss" / "UE4SS.dll").is_file():
        print("UE4SS is already installed, keeping it.")
        return
    print("Downloading UE4SS from its official GitHub release...")
    headers = {"User-Agent": "PukeyCheats-installer"}
    with urllib.request.urlopen(urllib.request.Request(API, headers=headers), timeout=30) as r:
        assets = json.load(r)["assets"]
    matches = [a for a in assets if re.fullmatch(r"UE4SS_v[\w.\-]+\.zip", a["name"])]
    if not matches:
        sys.exit("No UE4SS download found. Install it by hand (see read me.txt).")
    asset = max(matches, key=lambda a: a["updated_at"])
    with urllib.request.urlopen(urllib.request.Request(asset["browser_download_url"], headers=headers), timeout=120) as r:
        data = r.read()
    digest = asset.get("digest") or ""
    if digest.startswith("sha256:") and hashlib.sha256(data).hexdigest() != digest[7:]:
        sys.exit("Download is damaged (checksum mismatch). Try again.")
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        z.extractall(win64)
    print("Installed " + asset["name"])


def backup_save():
    saves = Path(os.environ.get("LOCALAPPDATA", "")) / GAME / "Saved" / "SaveGames"
    if os.environ.get("LOCALAPPDATA") and saves.is_dir():
        target = saves.with_name("SaveGames_backup_" + datetime.datetime.now().strftime("%Y%m%d_%H%M%S"))
        shutil.copytree(saves, target)
        print("Save backed up to " + str(target))
    else:
        print("No save folder found. Back up your save yourself if you have one.")


def main():
    args = [a for a in sys.argv[1:] if a != "--uninstall"]
    source = HERE / "ue4ss" / "Mods" / "PukeyCheats"
    win64 = locate(args)
    target = win64 / "ue4ss" / "Mods" / "PukeyCheats"
    print("Game found: " + str(win64))
    if game_running():
        sys.exit("Close the game first.")
    if "--uninstall" in sys.argv:
        shutil.rmtree(target, ignore_errors=True)
        print("Pukey Cheats removed. UE4SS was left in place.")
        return
    if not (source / "Scripts" / "main.lua").is_file():
        sys.exit("Mod files missing. Extract the whole ZIP first, then run install.py.")
    backup_save()
    install_ue4ss(win64)
    if target.resolve() != source.resolve():
        shutil.copytree(source, target, dirs_exist_ok=True)
    print("Done! Start the game and press F1 during a match.")


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print("Install failed: " + str(error))
    finally:
        if sys.stdin and sys.stdin.isatty():
            input("Press Enter to close.")
